import Foundation
import NIOCore
import NIOPosix
import NIOSSH

/// An interactive shell on a machine of the mesh: an SSH connection to a host the device links to, then, for a machine
/// only reachable through its reverse tunnel on another one, an SSH session nested in a `direct-tcpip` channel to the
/// tunnel's `127.0.0.1:<port>` on that machine, as `ssh -J` does; its terminal sized by `resize`.
final class SSHShell: @unchecked Sendable {
  /// A machine on the way: the first one reached at its address, each next one on the previous one's `127.0.0.1`.
  struct Hop: Equatable, Sendable {
    var name: String
    var address: String
    var port: Int
    var user: String
    /// The key its host key is checked under, see `KnownHosts`.
    var endpoint: String
  }

  private static let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
  private let lock = NSLock()
  private var root: Channel?
  private var session: Channel?
  private var size: (columns: Int, rows: Int)
  private var finished = false
  private var reason: String?
  /// The command run instead of the login shell, e.g. `hc attach t7`.
  let command: String?
  private let output: @Sendable (Data) -> Void
  private let ended: @Sendable (String?) -> Void

  /// Opens it through `hops`, signed in with `key` on each, the host keys checked with `knownHosts`; `output` gets
  /// what the shell prints, `ended` why it ended, nil when it exited; `command` runs instead of the shell.
  init(
    hops: [Hop], key: NIOSSHPrivateKey, knownHosts: KnownHosts, columns: Int, rows: Int, command: String? = nil,
    output: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable (String?) -> Void
  ) {
    self.size = (columns, rows)
    self.command = command
    self.output = output
    self.ended = ended
    guard let first = hops.first else {
      end("No way to reach the machine")
      return
    }
    let bootstrap = ClientBootstrap(group: Self.group)
      .connectTimeout(.seconds(5))
      .channelOption(ChannelOptions.socket(SocketOptionLevel(IPPROTO_TCP), TCP_NODELAY), value: 1)
      .channelInitializer { [self] channel in
        channel.eventLoop.makeCompletedFuture {
          try channel.pipeline.syncOperations.addHandlers(
            self.ssh(first, key: key, knownHosts: knownHosts, allocator: channel.allocator), ShellErrors(shell: self))
        }
      }
    bootstrap.connect(host: first.address, port: first.port).whenComplete { [self] result in
      switch result {
      case .failure(let error):
        end("Could not reach \(first.address):\(first.port): \(error)")
      case .success(let channel):
        lock.withLock { root = channel }
        channel.closeFuture.whenComplete { [self] _ in end(nil) }
        channel.eventLoop.execute { [self] in
          open(on: channel, rest: Array(hops.dropFirst()), key: key, knownHosts: knownHosts)
        }
      }
    }
  }

  /// Types `data` into the shell.
  func write(_ data: Data) {
    guard let session = lock.withLock({ self.session }) else {
      return
    }
    var buffer = session.allocator.buffer(capacity: data.count)
    buffer.writeBytes(data)
    session.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer)), promise: nil)
  }

  /// Tells the shell its terminal is now `columns` by `rows`.
  func resize(columns: Int, rows: Int) {
    let session = lock.withLock { () -> Channel? in
      size = (columns, rows)
      return self.session
    }
    session?.triggerUserOutboundEvent(
      SSHChannelRequestEvent.WindowChangeRequest(
        terminalCharacterWidth: columns, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0),
      promise: nil)
  }

  /// Ends it.
  func close() {
    lock.withLock { root }?.close(promise: nil)
  }

  /// Records why it failed, the first reason winning.
  fileprivate func fail(_ reason: String) {
    lock.withLock {
      if self.reason == nil {
        self.reason = reason
      }
    }
  }

  private func end(_ reason: String?) {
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
    close()
  }

  private func ssh(_ hop: Hop, key: NIOSSHPrivateKey, knownHosts: KnownHosts, allocator: ByteBufferAllocator)
    -> NIOSSHHandler
  {
    let auth = ShellAuthentication(hop: hop, key: key, shell: self)
    let check = ShellHostKeyCheck(hop: hop, knownHosts: knownHosts, shell: self)
    return NIOSSHHandler(
      role: .client(.init(userAuthDelegate: auth, serverAuthDelegate: check)), allocator: allocator,
      inboundChildChannelInitializer: nil)
  }

  /// Opens, on the SSH connection of `channel`, the tunnel to the next hop of `rest`, else the shell.
  private func open(on channel: Channel, rest: [Hop], key: NIOSSHPrivateKey, knownHosts: KnownHosts) {
    let handler: NIOSSHHandler
    do {
      handler = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
    } catch {
      end("No SSH handler: \(error)")
      return
    }
    let promise = channel.eventLoop.makePromise(of: Channel.self)
    guard let next = rest.first else {
      handler.createChannel(promise, channelType: .session) { [self] child, _ in
        child.eventLoop.makeCompletedFuture {
          try child.pipeline.syncOperations.addHandler(ShellSession(shell: self))
        }
      }
      promise.futureResult.whenComplete { [self] result in
        switch result {
        case .success(let session): lock.withLock { self.session = session }
        case .failure(let error): end("Could not open a shell: \(error)")
        }
      }
      return
    }
    let target = SSHChannelType.DirectTCPIP(
      targetHost: "127.0.0.1", targetPort: next.port,
      originatorAddress: try! SocketAddress(ipAddress: "127.0.0.1", port: 0))
    handler.createChannel(promise, channelType: .directTCPIP(target)) { [self] child, _ in
      child.eventLoop.makeCompletedFuture {
        try child.pipeline.syncOperations.addHandlers(
          ChannelBytes(), ssh(next, key: key, knownHosts: knownHosts, allocator: child.allocator),
          ShellErrors(shell: self))
      }
    }
    promise.futureResult.whenComplete { [self] result in
      switch result {
      case .success(let child):
        open(on: child, rest: Array(rest.dropFirst()), key: key, knownHosts: knownHosts)
      case .failure(let error):
        end("Could not open the tunnel to \(next.name) on port \(next.port): \(error)")
      }
    }
  }

  fileprivate var currentSize: (columns: Int, rows: Int) {
    return lock.withLock { size }
  }

  fileprivate func received(_ data: Data) {
    output(data)
  }
}

/// Carries the bytes of an SSH channel as plain bytes, for an SSH connection nested in it.
private final class ChannelBytes: ChannelDuplexHandler, @unchecked Sendable {
  typealias InboundIn = SSHChannelData
  typealias InboundOut = ByteBuffer
  typealias OutboundIn = ByteBuffer
  typealias OutboundOut = SSHChannelData

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let data = unwrapInboundIn(data)
    guard case .channel = data.type, case .byteBuffer(let buffer) = data.data else {
      return
    }
    context.fireChannelRead(wrapInboundOut(buffer))
  }

  func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
    let buffer = unwrapOutboundIn(data)
    context.write(wrapOutboundOut(SSHChannelData(type: .channel, data: .byteBuffer(buffer))), promise: promise)
  }
}

/// The session running the shell: asks for a terminal, then the shell or the command, and passes what it prints on.
private final class ShellSession: ChannelInboundHandler, @unchecked Sendable {
  typealias InboundIn = SSHChannelData
  private let shell: SSHShell

  init(shell: SSHShell) {
    self.shell = shell
  }

  func handlerAdded(context: ChannelHandlerContext) {
    _ = context.channel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
  }

  func channelActive(context: ChannelHandlerContext) {
    let size = shell.currentSize
    let terminal = SSHChannelRequestEvent.PseudoTerminalRequest(
      wantReply: true, term: "xterm-256color", terminalCharacterWidth: size.columns, terminalRowHeight: size.rows,
      terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: .init([:]))
    context.triggerUserOutboundEvent(terminal, promise: nil)
    if let command = shell.command {
      context.triggerUserOutboundEvent(
        SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
    } else {
      context.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
    }
    context.fireChannelActive()
  }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let data = unwrapInboundIn(data)
    guard case .byteBuffer(var buffer) = data.data, let bytes = buffer.readBytes(length: buffer.readableBytes) else {
      return
    }
    shell.received(Data(bytes))
  }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    switch event {
    case is SSHChannelRequestEvent.ExitStatus, is ChannelEvent:
      context.close(promise: nil)
    default:
      context.fireUserInboundEventTriggered(event)
    }
  }

  func channelInactive(context: ChannelHandlerContext) {
    shell.close()
  }
}

/// Signs in with the device's key, once.
private final class ShellAuthentication: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
  private let hop: SSHShell.Hop
  private let key: NIOSSHPrivateKey
  private let shell: SSHShell
  private var offered = false

  init(hop: SSHShell.Hop, key: NIOSSHPrivateKey, shell: SSHShell) {
    self.hop = hop
    self.key = key
    self.shell = shell
  }

  func nextAuthenticationType(
    availableMethods: NIOSSHAvailableUserAuthenticationMethods,
    nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
  ) {
    guard !offered, availableMethods.contains(.publicKey) else {
      shell.fail("\(hop.name) refused this device's key for \(hop.user)")
      nextChallengePromise.succeed(nil)
      return
    }
    offered = true
    nextChallengePromise.succeed(
      NIOSSHUserAuthenticationOffer(username: hop.user, serviceName: "", offer: .privateKey(.init(privateKey: key))))
  }
}

/// Checks a hop's host key against the one known, trusting a new one as `accept-new` does.
private final class ShellHostKeyCheck: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
  private let hop: SSHShell.Hop
  private let knownHosts: KnownHosts
  private let shell: SSHShell

  init(hop: SSHShell.Hop, knownHosts: KnownHosts, shell: SSHShell) {
    self.hop = hop
    self.knownHosts = knownHosts
    self.shell = shell
  }

  func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
    let key = String(openSSHPublicKey: hostKey)
    switch knownHosts.check(key, for: hop.endpoint) {
    case .new, .matches:
      validationCompletePromise.succeed(())
    case .changed(let known):
      let reason = "The host key of \(hop.name) changed: it was \(known), it is \(key)"
      shell.fail(reason)
      validationCompletePromise.fail(MeshShellFailure(description: reason))
    }
  }
}

/// Ends the shell on any error, keeping it as the reason.
private final class ShellErrors: ChannelInboundHandler, @unchecked Sendable {
  typealias InboundIn = Any
  private let shell: SSHShell

  init(shell: SSHShell) {
    self.shell = shell
  }

  func errorCaught(context: ChannelHandlerContext, error: Error) {
    shell.fail("SSH failed: \(error)")
    context.close(promise: nil)
  }
}

struct MeshShellFailure: Error, CustomStringConvertible {
  let description: String
}
