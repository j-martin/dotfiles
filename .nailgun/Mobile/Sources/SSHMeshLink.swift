import Foundation
import MeshCore
import NIOCore
import NIOPosix
import NIOSSH

/// Links the device to a host of the mesh over SSH: an SSH session running `stapler daemon mesh serve` there, its
/// standard input and output carrying the mesh's JSON lines, as a Mac's `ssh` link does.
final class SSHMeshTransport: Sendable {
  private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
  private let knownHosts: KnownHosts

  init(knownHosts: KnownHosts) {
    self.knownHosts = knownHosts
  }

  /// Opens a link to `host` for `router`, then calls `ended` with why it ended, nil when it closed cleanly.
  /// Returns what closes it.
  func connect(
    _ host: MeshHost, key: DeviceKey, router: MeshRouter, ended: @escaping @Sendable (String?) -> Void
  ) -> SSHMeshConnection {
    let connection = SSHMeshConnection(ended: ended)
    open(host, auth: KeyAuthentication(host: host, key: key.sshKey, connection: connection), connection: connection) {
      MeshSessionHandler(host: host, router: router, connection: connection)
    }
    return connection
  }

  /// How `run` signs in.
  enum SignIn: Sendable {
    /// As the host's user, with the device's key.
    case key(DeviceKey)
    case password(user: String, password: String)
  }

  /// Runs `command` on `host`, signed in as `signIn` says; throws why it failed, its standard error when it exited
  /// with a failure.
  func run(_ command: String, on host: MeshHost, signIn: SignIn) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      let connection = SSHMeshConnection { reason in
        if let reason {
          continuation.resume(throwing: MeshFailure(description: reason))
        } else {
          continuation.resume()
        }
      }
      let auth: NIOSSHClientUserAuthenticationDelegate & Sendable
      switch signIn {
      case .key(let key):
        auth = KeyAuthentication(host: host, key: key.sshKey, connection: connection)
      case .password(let user, let password):
        auth = PasswordAuthentication(host: host, user: user, password: password, connection: connection)
      }
      open(host, auth: auth, connection: connection) {
        CommandHandler(command: command, host: host, connection: connection)
      }
    }
  }

  private func open(
    _ host: MeshHost, auth: NIOSSHClientUserAuthenticationDelegate & Sendable, connection: SSHMeshConnection,
    session: @escaping @Sendable () -> ChannelHandler
  ) {
    let serverAuth = HostKeyCheck(endpoint: host.endpoint, knownHosts: knownHosts, connection: connection)
    let bootstrap = ClientBootstrap(group: group)
      .connectTimeout(.seconds(10))
      .channelOption(ChannelOptions.socket(SocketOptionLevel(IPPROTO_TCP), TCP_NODELAY), value: 1)
      .channelInitializer { channel in
        channel.eventLoop.makeCompletedFuture {
          let ssh = NIOSSHHandler(
            role: .client(.init(userAuthDelegate: auth, serverAuthDelegate: serverAuth)),
            allocator: channel.allocator, inboundChildChannelInitializer: nil)
          try channel.pipeline.syncOperations.addHandlers(ssh, ConnectionErrors(connection: connection))
        }
      }
    bootstrap.connect(host: host.address, port: host.port).whenComplete { result in
      switch result {
      case .failure(let error):
        connection.end("Could not reach \(host.address):\(host.port): \(error)")
      case .success(let channel):
        connection.opened(channel)
        channel.closeFuture.whenComplete { _ in connection.end(nil) }
        channel.eventLoop.execute {
          Self.openSession(on: channel, host: host, connection: connection, handler: session)
        }
      }
    }
  }

  private static func openSession(
    on channel: Channel, host: MeshHost, connection: SSHMeshConnection,
    handler: @escaping @Sendable () -> ChannelHandler
  ) {
    do {
      let ssh = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
      let promise = channel.eventLoop.makePromise(of: Channel.self)
      ssh.createChannel(promise, channelType: .session) { child, type in
        guard type == .session else {
          return child.eventLoop.makeFailedFuture(MeshFailure(description: "Unexpected SSH channel \(type)"))
        }
        return child.eventLoop.makeCompletedFuture {
          try child.pipeline.syncOperations.addHandler(handler())
        }
      }
      promise.futureResult.whenFailure { error in
        connection.end("Could not open an SSH session on \(host.name): \(error)")
        channel.close(promise: nil)
      }
    } catch {
      connection.end("No SSH handler for \(host.name): \(error)")
      channel.close(promise: nil)
    }
  }
}

/// One SSH connection to a host: closes it, and reports once why it ended.
final class SSHMeshConnection: @unchecked Sendable {
  private let lock = NSLock()
  private var channel: Channel?
  private var reason: String?
  private var finished = false
  private var closing = false
  private let ended: @Sendable (String?) -> Void

  fileprivate init(ended: @escaping @Sendable (String?) -> Void) {
    self.ended = ended
  }

  /// Ends the connection.
  func close() {
    let channel = lock.withLock {
      closing = true
      return self.channel
    }
    channel?.close(promise: nil)
  }

  fileprivate func opened(_ channel: Channel) {
    let close = lock.withLock {
      self.channel = channel
      return closing
    }
    if close {
      channel.close(promise: nil)
    }
  }

  /// Records why it failed, the first reason winning.
  fileprivate func fail(_ reason: String) {
    lock.withLock {
      if self.reason == nil {
        self.reason = reason
      }
    }
  }

  /// Reports that it ended, once, with the first reason recorded.
  fileprivate func end(_ reason: String?) {
    let report: String?? = lock.withLock {
      guard !finished else {
        return .none
      }
      finished = true
      return .some(self.reason ?? reason)
    }
    if case .some(let reason) = report {
      ended(reason)
    }
  }
}

/// Signs in with the device's key, once.
private final class KeyAuthentication: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
  private let host: MeshHost
  private let key: NIOSSHPrivateKey
  private let connection: SSHMeshConnection
  private var offered = false

  init(host: MeshHost, key: NIOSSHPrivateKey, connection: SSHMeshConnection) {
    self.host = host
    self.key = key
    self.connection = connection
  }

  func nextAuthenticationType(
    availableMethods: NIOSSHAvailableUserAuthenticationMethods,
    nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
  ) {
    guard !offered, availableMethods.contains(.publicKey) else {
      connection.fail(
        "\(host.name) refused this device's key for \(host.user): sign in to install it, from the host's settings")
      nextChallengePromise.succeed(nil)
      return
    }
    offered = true
    nextChallengePromise.succeed(
      NIOSSHUserAuthenticationOffer(
        username: host.user, serviceName: "", offer: .privateKey(.init(privateKey: key))))
  }
}

/// Signs in with a password, once.
private final class PasswordAuthentication: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
  private let host: MeshHost
  private let user: String
  private let password: String
  private let connection: SSHMeshConnection
  private var offered = false

  init(host: MeshHost, user: String, password: String, connection: SSHMeshConnection) {
    self.host = host
    self.user = user
    self.password = password
    self.connection = connection
  }

  func nextAuthenticationType(
    availableMethods: NIOSSHAvailableUserAuthenticationMethods,
    nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
  ) {
    guard availableMethods.contains(.password) else {
      connection.fail("\(host.name) does not take passwords over SSH (PasswordAuthentication in its sshd_config)")
      nextChallengePromise.succeed(nil)
      return
    }
    guard !offered else {
      connection.fail("\(host.name) refused the password of \(user)")
      nextChallengePromise.succeed(nil)
      return
    }
    offered = true
    nextChallengePromise.succeed(
      NIOSSHUserAuthenticationOffer(username: user, serviceName: "", offer: .password(.init(password: password))))
  }
}

/// Trusts a host's key the first time, then only that key.
private final class HostKeyCheck: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
  private let endpoint: String
  private let knownHosts: KnownHosts
  private let connection: SSHMeshConnection

  init(endpoint: String, knownHosts: KnownHosts, connection: SSHMeshConnection) {
    self.endpoint = endpoint
    self.knownHosts = knownHosts
    self.connection = connection
  }

  func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
    let key = String(openSSHPublicKey: hostKey)
    switch knownHosts.check(key, for: endpoint) {
    case .new, .matches:
      validationCompletePromise.succeed(())
    case .changed(let known):
      let reason =
        "The host key of \(endpoint) changed: it was \(known), it is \(key). Forget it in the host's settings once"
        + " you know why."
      connection.fail(reason)
      validationCompletePromise.fail(MeshFailure(description: reason))
    }
  }
}

/// Closes the connection on any error, keeping it as the reason.
private final class ConnectionErrors: ChannelInboundHandler, @unchecked Sendable {
  typealias InboundIn = Any
  private let connection: SSHMeshConnection

  init(connection: SSHMeshConnection) {
    self.connection = connection
  }

  func errorCaught(context: ChannelHandlerContext, error: Error) {
    connection.fail("SSH failed: \(error)")
    context.close(promise: nil)
  }
}

/// The SSH session running `stapler daemon mesh serve`: a mesh link reading its output line by line.
private final class MeshSessionHandler: ChannelDuplexHandler, @unchecked Sendable {
  typealias InboundIn = SSHChannelData
  typealias OutboundIn = SSHChannelData
  typealias OutboundOut = SSHChannelData

  /// The most of the host's standard error kept, to tell why it failed.
  private static let errorLimit = 2000

  private let host: MeshHost
  private let router: MeshRouter
  private let connection: SSHMeshConnection
  private var link: MeshLink?
  private var pending = Data()
  private var errors = ""
  private var exitStatus: Int?

  init(host: MeshHost, router: MeshRouter, connection: SSHMeshConnection) {
    self.host = host
    self.router = router
    self.connection = connection
  }

  func handlerAdded(context: ChannelHandlerContext) {
    let option = context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
    let bound = NIOLoopBound(context, eventLoop: context.eventLoop)
    option.whenFailure { error in bound.value.fireErrorCaught(error) }
  }

  func channelActive(context: ChannelHandlerContext) {
    let channel = context.channel
    let link = MeshLink(
      host: host.name,
      write: { line in
        guard channel.isActive else {
          throw MeshFailure(description: "The link is closed")
        }
        var buffer = channel.allocator.buffer(capacity: line.count)
        buffer.writeBytes(line)
        channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer)), promise: nil)
      },
      close: { channel.close(promise: nil) })
    self.link = link
    let router = router
    router.queue.async { router.attach(link) }
    let exec = SSHChannelRequestEvent.ExecRequest(command: host.command, wantReply: true)
    let bound = NIOLoopBound(context, eventLoop: context.eventLoop)
    context.triggerUserOutboundEvent(exec).whenFailure { error in
      self.connection.fail("Could not run \(self.host.command) on \(self.host.name): \(error)")
      bound.value.close(promise: nil)
    }
    context.fireChannelActive()
  }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let data = unwrapInboundIn(data)
    guard case .byteBuffer(let buffer) = data.data else {
      return
    }
    let bytes = Data(buffer.readableBytesView)
    switch data.type {
    case .channel:
      pending.append(bytes)
      readLines()
    case .stdErr:
      errors = String((errors + String(decoding: bytes, as: UTF8.self)).suffix(Self.errorLimit))
    default:
      break
    }
  }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    switch event {
    case let status as SSHChannelRequestEvent.ExitStatus:
      exitStatus = status.exitStatus
    case is ChannelFailureEvent:
      connection.fail("\(host.name) refused to run \(host.command)")
      context.close(promise: nil)
    case ChannelEvent.inputClosed:
      context.close(promise: nil)
    default:
      context.fireUserInboundEventTriggered(event)
    }
  }

  func channelInactive(context: ChannelHandlerContext) {
    let errors = errors.trimmingCharacters(in: .whitespacesAndNewlines)
    if let status = exitStatus, status != 0 {
      connection.fail(
        "\(host.command) exited with \(status) on \(host.name)" + (errors.isEmpty ? "" : ": \(errors)"))
    } else if !errors.isEmpty {
      connection.fail(errors)
    }
    if let link {
      let router = router
      router.queue.async { router.detach(link) }
    }
    context.channel.parent?.close(promise: nil)
    context.fireChannelInactive()
  }

  private func readLines() {
    guard let link else {
      return
    }
    while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
      let line = pending[pending.startIndex..<newline]
      pending = Data(pending[pending.index(after: newline)...])
      if !line.isEmpty {
        router.receive(Data(line), on: link)
      }
    }
  }
}

/// Runs a command in an SSH session, failing the connection when it does not exit with 0.
private final class CommandHandler: ChannelInboundHandler, @unchecked Sendable {
  typealias InboundIn = SSHChannelData

  private static let errorLimit = 2000

  private let command: String
  private let host: MeshHost
  private let connection: SSHMeshConnection
  private var errors = ""
  private var exitStatus: Int?

  init(command: String, host: MeshHost, connection: SSHMeshConnection) {
    self.command = command
    self.host = host
    self.connection = connection
  }

  func handlerAdded(context: ChannelHandlerContext) {
    let option = context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
    let bound = NIOLoopBound(context, eventLoop: context.eventLoop)
    option.whenFailure { error in bound.value.fireErrorCaught(error) }
  }

  func channelActive(context: ChannelHandlerContext) {
    let exec = SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true)
    let bound = NIOLoopBound(context, eventLoop: context.eventLoop)
    context.triggerUserOutboundEvent(exec).whenFailure { error in
      self.connection.fail("Could not run a command on \(self.host.name): \(error)")
      bound.value.close(promise: nil)
    }
    context.fireChannelActive()
  }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let data = unwrapInboundIn(data)
    guard case .byteBuffer(let buffer) = data.data, data.type == .stdErr else {
      return
    }
    errors = String((errors + String(decoding: buffer.readableBytesView, as: UTF8.self)).suffix(Self.errorLimit))
  }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    switch event {
    case let status as SSHChannelRequestEvent.ExitStatus:
      exitStatus = status.exitStatus
    case is ChannelFailureEvent:
      connection.fail("\(host.name) refused to run a command")
      context.close(promise: nil)
    case ChannelEvent.inputClosed:
      context.close(promise: nil)
    default:
      context.fireUserInboundEventTriggered(event)
    }
  }

  func channelInactive(context: ChannelHandlerContext) {
    let errors = errors.trimmingCharacters(in: .whitespacesAndNewlines)
    switch exitStatus {
    case 0:
      break
    case .some(let status):
      connection.fail("The command exited with \(status) on \(host.name)" + (errors.isEmpty ? "" : ": \(errors)"))
    case nil:
      connection.fail("The command ended on \(host.name) without an exit status")
    }
    context.channel.parent?.close(promise: nil)
    context.fireChannelInactive()
  }
}
