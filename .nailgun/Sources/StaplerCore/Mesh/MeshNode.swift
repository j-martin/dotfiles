import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// This machine's node of the mesh: it listens at `MeshSettings.socketPath`, where `mesh serve` brings the ssh
/// connections of the other machines' nodes, `mesh status` asks it how the mesh is and `mesh send` sends an event, and
/// it connects to each host of the setting over ssh, with this machine's key for it, again every `retrySeconds` while
/// down. Every machine passes on the `peers`, events and replies it did not see yet, so each reaches every machine
/// however they are linked. Its state lives on its own queue; `onEvent` and `onChange` are called there.
public final class MeshNode: @unchecked Sendable {
  /// Answers an event, with its arguments and the machine it comes from: `session` replies, once, and may show text and
  /// ask questions on that machine meanwhile.
  public typealias EventHandler = (
    _ event: String, _ arguments: [String], _ from: String, _ session: MeshSession
  ) -> Void
  /// An answer to a request, from a machine.
  public struct Reply: Equatable, Sendable {
    public var from: String
    public var arguments: [String]
  }

  public let settings: MeshSettings
  public var name: String { settings.name }
  /// Called with each event another machine sends.
  public var onEvent: EventHandler?
  /// Called when the links change.
  public var onChange: (() -> Void)?

  private let socketPath: String
  private let retrySeconds: Int
  private let log: (String, String) -> Void
  private let queue = DispatchQueue(label: "mesh")
  private var links: [Link] = []
  private var graph = MeshGraph()
  private var seen = MeshSeen()
  private var pending: [String: Pending] = [:]
  /// The prompts of this machine's sessions waiting for their answer, by id.
  private var waiting: [String: AnswerBox] = [:]
  private var down: [String: String] = [:]
  /// Why the reverse port of a host's link did not open, by host, until it links again.
  private var forwardFailures: [String: String] = [:]
  private var listener: Int32 = -1
  private var timer: DispatchSourceTimer?
  private var stopped = false

  /// A request waiting for its replies.
  private struct Pending {
    var replies: [Reply] = []
    let expected: Int
    /// Called with each reply as it comes.
    let each: (Reply) -> Void
    let done: ([Reply]) -> Void
    /// The command that made the request, which gets the `output` and `prompt` of the machines handling it.
    var command: Link?
  }

  /// The answer to a prompt, once it came.
  fileprivate final class AnswerBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    var line: String?
    /// The id of its prompt, set on the queue once sent.
    var id: String?
  }

  /// How long a `mesh` command's request waits for the replies, and a session for an answer, e.g. a machine syncing
  /// while its questions wait for someone to answer them.
  public static let commandRequestSeconds = 3600.0

  /// A connection to another node, or to a `mesh` command.
  /// Used only on the node's queue, but handed across threads to get there.
  private final class Link: @unchecked Sendable {
    /// The machine at the other end, once its `hello` came; nil for a command.
    var machine: String?
    /// The host of the setting it was opened to, for one opened over ssh.
    let host: String?
    let write: FileHandle
    private let shutDown: () -> Void
    var first = true
    /// False once its reader ended: its descriptor may then be another connection's.
    var open = true

    init(host: String?, write: FileHandle, close: @escaping () -> Void) {
      self.host = host
      self.write = write
      self.shutDown = close
    }

    /// Ends the link, its reader then ending too; nothing once that happened.
    func close() {
      if open {
        shutDown()
      }
    }
  }

  /// - Parameter log: Logs a message at a level, e.g. `info`.
  public init(
    settings: MeshSettings, socketPath: String = MeshSettings.socketPath, retrySeconds: Int = 30,
    log: @escaping (String, String) -> Void
  ) {
    self.settings = settings
    self.socketPath = socketPath
    self.retrySeconds = retrySeconds
    self.log = log
  }

  /// Listens and connects to the hosts. Throws when another node listens at the socket.
  public func start() throws {
    // Writing to the pipe of an ssh gone would kill the process.
    signal(SIGPIPE, SIG_IGN)
    try FileManager.default.createDirectory(
      atPath: (socketPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    listener = try UnixSocket.listening(path: socketPath)
    let listener = listener
    Thread { [weak self] in
      while let connection = UnixSocket.accept(listener) {
        self?.queue.async { [weak self] in self?.adopt(connection) }
      }
    }.start()
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: .seconds(retrySeconds))
    timer.setEventHandler { [weak self] in self?.connectHosts() }
    timer.resume()
    self.timer = timer
    log("Mesh node \(name) listening at \(socketPath), \(settings.hosts.count) hosts", "info")
  }

  /// Closes the links and the socket.
  public func stop() {
    queue.sync {
      stopped = true
      timer?.cancel()
      for link in links {
        link.close()
      }
      links = []
      if listener >= 0 {
        shutdown(listener, Int32(SHUT_RDWR))
        Foundation.close(listener)
        unlink(socketPath)
      }
    }
  }

  /// Sends `event` to every other machine.
  public func send(_ event: String, arguments: [String] = []) {
    queue.async {
      self.originate(MeshMessage(kind: .event, from: self.name, event: event, arguments: arguments))
    }
  }

  /// Sends `event` to every other machine, then calls `completion` on the node's queue with their replies, once every
  /// machine reachable replied or after `timeout` seconds; at once with none when no machine is reachable.
  public func request(
    _ event: String, arguments: [String] = [], timeout: Double, completion: @escaping @Sendable ([Reply]) -> Void
  ) {
    queue.async {
      let expected = self.graph.reachable(from: self.name).count - 1
      guard expected > 0 else {
        completion([])
        return
      }
      self.ask(
        event, arguments: arguments, to: nil, expected: expected, timeout: timeout, each: { _ in }, done: completion)
    }
  }

  /// Sends `event` to every other machine, or the one it is `to`, waiting for `expected` replies or `timeout` seconds;
  /// the machines' output and prompts go to `command`. On the queue.
  private func ask(
    _ event: String, arguments: [String], to machine: String?, expected: Int, timeout: Double,
    command: Link? = nil, each: @escaping (Reply) -> Void, done: @escaping ([Reply]) -> Void
  ) {
    let message = MeshMessage(kind: .event, from: name, event: event, arguments: arguments, to: machine)
    pending[message.id] = Pending(expected: expected, each: each, done: done, command: command)
    originate(message)
    queue.asyncAfter(deadline: .now() + timeout) {
      self.finish(message.id)
    }
  }

  /// Sends the event of `message`, a `request` from a `mesh` command on `link`, to every other machine (or the one it
  /// is `to`), writing back each reply, then `done` with the machines that did not reply.
  private func relay(_ message: MeshMessage, for link: Link) {
    let reachable = Set(graph.reachable(from: name).keys).subtracting([name])
    let wanted = message.to.map { Set([$0]) } ?? reachable
    let machines = wanted.intersection(reachable)
    let finish: ([Reply]) -> Void = { [weak self] replies in
      guard let self else {
        return
      }
      let silent = wanted.subtracting(replies.map(\.from)).sorted()
      self.write(MeshMessage(kind: .done, from: self.name, peers: silent), to: link)
      link.close()
    }
    guard let event = message.event, !machines.isEmpty else {
      finish([])
      return
    }
    ask(
      event, arguments: message.arguments ?? [], to: message.to, expected: machines.count,
      timeout: Self.commandRequestSeconds, command: link,
      each: { [weak self] reply in
        guard let self else {
          return
        }
        self.write(MeshMessage(kind: .reply, from: reply.from, arguments: reply.arguments), to: link)
      }, done: finish)
  }

  /// Returns how the mesh is.
  public func status() -> MeshStatus {
    return queue.sync { currentStatus() }
  }

  private func currentStatus() -> MeshStatus {
    var status = MeshStatus(
      name: name, links: linkedMachines(), machines: graph.reachable(from: name), down: down)
    status.tunnels = meshTunnels()
    return status
  }

  /// The reverse tunnels the links to the hosts with a `reversePort` carry.
  private func meshTunnels() -> [SSHTunnel] {
    let linked = Set(links.compactMap(\.host))
    return settings.hosts.compactMap { host in
      guard let port = host.reversePort, linked.contains(host.name) else {
        return nil
      }
      return SSHTunnel(host: host.name, port: port, mesh: true, failure: forwardFailures[host.name])
    }
  }

  private func linkedMachines() -> [String] {
    return Array(Set(links.compactMap(\.machine))).sorted()
  }

  // MARK: Links

  /// Opens a link over ssh to each host with none.
  private func connectHosts() {
    guard !stopped else {
      return
    }
    let linked = Set(links.flatMap { [$0.machine, $0.host].compactMap { $0 } })
    for host in settings.hosts where !linked.contains(host.name) && host.name != name {
      connect(host)
    }
  }

  private func connect(_ host: MeshSettings.Host) {
    let key = SSHHostKey(host: host.destination, options: host.options)
    guard key.isReady else {
      down[host.name] = "no key: run `stapler ssh key \(host.destination)`"
      return
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Shell.which("ssh") ?? "/usr/bin/ssh")
    let user = ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.userName
    process.arguments = host.linkArguments(connectOptions: key.connectOptions, user: user)
    forwardFailures[host.name] = nil
    let input = Pipe()
    let output = Pipe()
    let errors = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = errors
    do {
      try process.run()
    } catch {
      down[host.name] = "ssh did not start: \(error)"
      return
    }
    let link = Link(host: host.name, write: input.fileHandleForWriting) {
      try? input.fileHandleForWriting.close()
      process.terminate()
    }
    let name = host.name
    Thread { [weak self] in
      // Read as it comes, as ssh says a reverse port failed while the link stays open.
      var collected = Data()
      var failed = false
      while true {
        var bytes = [UInt8](repeating: 0, count: 4096)
        let count = read(errors.fileHandleForReading.fileDescriptor, &bytes, bytes.count)
        if count < 0, errno == EINTR {
          continue
        }
        guard count > 0 else {
          break
        }
        collected.append(contentsOf: bytes[0..<count])
        if !failed, let failure = MeshSettings.Host.forwardFailure(String(decoding: collected, as: UTF8.self)) {
          failed = true
          self?.queue.async { [weak self] in
            self?.forwardFailures[name] = failure
            self?.log("Mesh link to \(name): \(failure)", "warning")
          }
        }
      }
      let message = String(decoding: collected, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      process.waitUntilExit()
      self?.queue.async { [weak self] in
        guard let self, !self.stopped else {
          return
        }
        let reason = message.isEmpty ? "ssh exited with \(process.terminationStatus)" : message
        self.down[name] = String(reason.suffix(300))
        self.log("Mesh link to \(name) closed: \(reason)", "info")
      }
    }.start()
    open(link, reading: output.fileHandleForReading)
  }

  /// Takes a connection to the socket, from `mesh serve` or another `mesh` command.
  private func adopt(_ connection: Int32) {
    let handle = FileHandle(fileDescriptor: connection, closeOnDealloc: false)
    let link = Link(host: nil, write: handle) {
      shutdown(connection, Int32(SHUT_RDWR))
    }
    open(link, reading: handle, closing: connection)
  }

  /// Adds `link`, says hello on it, and reads its lines until it closes.
  private func open(_ link: Link, reading: FileHandle, closing descriptor: Int32? = nil) {
    links.append(link)
    write(MeshMessage(kind: .hello, from: name, peers: linkedMachines()), to: link)
    Thread { [weak self] in
      var buffer = Data()
      while true {
        // Not `availableData`, which traps on Linux when the peer resets the connection, nor `read(upToCount:)`, which
        // waits there for the whole count: an error ends the link as its end does.
        var bytes = [UInt8](repeating: 0, count: 65_536)
        let count = read(reading.fileDescriptor, &bytes, bytes.count)
        if count < 0, errno == EINTR {
          continue
        }
        guard count > 0 else {
          break
        }
        let chunk = Data(bytes[0..<count])
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          let line = buffer[buffer.startIndex..<newline]
          buffer.removeSubrange(buffer.startIndex...newline)
          if let message = MeshMessage.parse(Data(line)) {
            self?.queue.async { [weak self] in self?.received(message, on: link) }
          }
        }
      }
      guard let self else {
        if let descriptor {
          Foundation.close(descriptor)
        }
        return
      }
      self.queue.async { self.closed(link, descriptor: descriptor) }
    }.start()
  }

  /// Forgets `link` once its reader ended, then closes its descriptor: only here, on the queue, so no `shutdown` or
  /// write reaches the descriptor once it may be reused.
  private func closed(_ link: Link, descriptor: Int32?) {
    links.removeAll { $0 === link }
    link.close()
    link.open = false
    if let descriptor {
      Foundation.close(descriptor)
    }
    if let machine = link.machine {
      log("Mesh link to \(machine) gone", "info")
      changed()
    }
  }

  private func write(_ message: MeshMessage, to link: Link) {
    guard link.open else {
      return
    }
    do {
      try link.write.write(contentsOf: message.line())
    } catch {
      link.close()
    }
  }

  /// Tells every machine this one's links, after they changed.
  private func changed() {
    graph.update(name, links: linkedMachines())
    originate(MeshMessage(kind: .peers, from: name, peers: linkedMachines()))
    onChange?()
  }

  // MARK: Messages

  private func received(_ message: MeshMessage, on link: Link) {
    defer { link.first = false }
    switch message.kind {
    case .hello:
      guard message.from != name else {
        link.close()
        return
      }
      link.machine = message.from
      if let host = link.host, host != message.from {
        log("Mesh host \(host) says it is \(message.from): name it so in the mesh setting", "warning")
      }
      down[link.host ?? message.from] = nil
      graph.update(message.from, links: message.peers ?? [])
      log("Mesh link to \(message.from)", "info")
      changed()
      return
    case .status:
      write(
        MeshMessage(
          kind: .status, from: name,
          arguments: [String(decoding: (try? JSONEncoder().encode(currentStatus())) ?? Data(), as: UTF8.self)]),
        to: link)
      link.close()
      return
    default:
      break
    }
    guard seen.insert(message.id) else {
      return
    }
    if link.machine == nil, message.kind == .request {
      relay(message, for: link)
      return
    }
    if link.machine == nil, message.kind == .answer {
      originate(message)
      return
    }
    if link.machine == nil, message.kind == .event {
      // From `mesh send` on this machine: done here too, as it is done everywhere.
      pass(message, except: link)
      deliver(message)
      link.close()
      return
    }
    pass(message, except: link)
    switch message.kind {
    case .peers:
      graph.update(message.from, links: message.peers ?? [])
      onChange?()
    case .event where message.from != name && (message.to == nil || message.to == name):
      deliver(message)
    case .output where message.to == name, .prompt where message.to == name:
      if let id = message.replyTo, let command = pending[id]?.command {
        write(message, to: command)
      }
    case .answer where message.to == name:
      if let id = message.replyTo, let box = waiting[id] {
        box.line = message.arguments?.first
        box.semaphore.signal()
      }
    case .reply where message.to == name:
      if let id = message.replyTo, var request = pending[id] {
        let reply = Reply(from: message.from, arguments: message.arguments ?? [])
        request.replies.append(reply)
        pending[id] = request
        request.each(reply)
        if request.replies.count >= request.expected {
          finish(id)
        }
      }
    default:
      break
    }
  }

  /// Hands `message`, an event, to `onEvent`, with its session on the machine it came from.
  private func deliver(_ message: MeshMessage) {
    guard let event = message.event, let onEvent else {
      return
    }
    let session = MeshSession(
      node: self, event: event, arguments: message.arguments ?? [], from: message.from, id: message.id)
    onEvent(event, session.arguments, message.from, session)
  }

  // MARK: Sessions

  /// Sends `arguments` back to the machine of `session`, once.
  fileprivate func reply(_ session: MeshSession, _ arguments: [String]) {
    queue.async {
      guard !session.replied, session.from != self.name else {
        return
      }
      session.replied = true
      self.originate(
        MeshMessage(kind: .reply, from: self.name, arguments: arguments, replyTo: session.id, to: session.from))
    }
  }

  /// Sends `kind`, `output` or `prompt`, with `text` to the machine of `session`, a prompt's answer put in `box`.
  fileprivate func send(_ kind: MeshMessage.Kind, _ text: String, for session: MeshSession, waiting box: AnswerBox?) {
    queue.async {
      let message = MeshMessage(
        kind: kind, from: self.name, arguments: [text], replyTo: session.id, to: session.from)
      if let box {
        self.waiting[message.id] = box
        box.id = message.id
      }
      self.originate(message)
    }
  }

  /// Asks the prompt `line` on the machine of `session` and returns its answer, nil after `timeout` seconds. Blocks:
  /// never on the node's queue.
  fileprivate func ask(_ line: String, for session: MeshSession, timeout: Double) -> String? {
    let box = AnswerBox()
    send(.prompt, line, for: session, waiting: box)
    _ = box.semaphore.wait(timeout: .now() + timeout)
    queue.sync {
      if let id = box.id {
        waiting[id] = nil
      }
    }
    return box.line
  }

  /// Sends `message`, from this machine, to every link.
  private func originate(_ message: MeshMessage) {
    _ = seen.insert(message.id)
    pass(message, except: nil)
  }

  /// Passes `message` on to every other machine linked.
  private func pass(_ message: MeshMessage, except source: Link?) {
    for link in links where link !== source && link.machine != nil {
      write(message, to: link)
    }
  }

  private func finish(_ id: String) {
    guard let request = pending.removeValue(forKey: id) else {
      return
    }
    request.done(request.replies)
  }
}

/// The handling of an event from another machine: replies to it, once, and meanwhile shows text and asks questions on
/// that machine, e.g. `mesh sync` asking there whether to push here.
public final class MeshSession: @unchecked Sendable {
  public let event: String
  public let arguments: [String]
  /// The machine the event comes from.
  public let from: String
  /// The id of the event.
  let id: String
  private weak var node: MeshNode?
  /// Whether it replied, read and written on the node's queue.
  fileprivate var replied = false

  fileprivate init(node: MeshNode, event: String, arguments: [String], from: String, id: String) {
    self.node = node
    self.event = event
    self.arguments = arguments
    self.from = from
    self.id = id
  }

  /// Sends `arguments` back as the reply, once.
  public func reply(_ arguments: [String]) {
    node?.reply(self, arguments)
  }

  /// Shows `text` on the machine of the event.
  public func print(_ text: String) {
    node?.send(.output, text, for: self, waiting: nil)
  }

  /// Asks the prompt `line` (see `PromptProtocol`) on the machine of the event, and returns the answer line, nil
  /// when it does not come within `timeout` seconds or the node is gone. Blocks: never on the node's queue.
  public func ask(_ line: String, timeout: Double = MeshNode.commandRequestSeconds) -> String? {
    return node?.ask(line, for: self, timeout: timeout)
  }
}
