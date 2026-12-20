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
  /// Answers an event, with its arguments and the machine it comes from: `reply` sends an answer back, once.
  public typealias EventHandler = (
    _ event: String, _ arguments: [String], _ from: String, _ reply: @escaping ([String]) -> Void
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
  private var down: [String: String] = [:]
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
  }

  /// How long a `mesh` command's request waits for the replies, e.g. each machine pulling and rebuilding.
  public static let commandRequestSeconds = 900.0

  /// A connection to another node, or to a `mesh` command.
  private final class Link {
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
        self?.queue.async { self?.adopt(connection) }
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
    _ event: String, arguments: [String] = [], timeout: Double, completion: @escaping ([Reply]) -> Void
  ) {
    queue.async {
      let expected = self.graph.reachable(from: self.name).count - 1
      guard expected > 0 else {
        completion([])
        return
      }
      self.ask(event, arguments: arguments, expected: expected, timeout: timeout, each: { _ in }, done: completion)
    }
  }

  /// Sends `event` to every other machine, waiting for `expected` replies or `timeout` seconds. On the queue.
  private func ask(
    _ event: String, arguments: [String], expected: Int, timeout: Double, each: @escaping (Reply) -> Void,
    done: @escaping ([Reply]) -> Void
  ) {
    let message = MeshMessage(kind: .event, from: name, event: event, arguments: arguments)
    pending[message.id] = Pending(expected: expected, each: each, done: done)
    originate(message)
    queue.asyncAfter(deadline: .now() + timeout) {
      self.finish(message.id)
    }
  }

  /// Sends the event of `message`, a `request` from a `mesh` command on `link`, to every other machine, writing back
  /// each reply, then `done` with the machines that did not reply.
  private func relay(_ message: MeshMessage, for link: Link) {
    let machines = Set(graph.reachable(from: name).keys).subtracting([name])
    let finish: ([Reply]) -> Void = { [weak self] replies in
      guard let self else {
        return
      }
      let silent = machines.subtracting(replies.map(\.from)).sorted()
      self.write(MeshMessage(kind: .done, from: self.name, peers: silent), to: link)
      link.close()
    }
    guard let event = message.event, !machines.isEmpty else {
      finish([])
      return
    }
    ask(
      event, arguments: message.arguments ?? [], expected: machines.count, timeout: Self.commandRequestSeconds,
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
    return MeshStatus(
      name: name, links: linkedMachines(), machines: graph.reachable(from: name), down: down)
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
    process.arguments =
      key.connectOptions + [
        "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15",
        "-o", "ServerAliveCountMax=3", host.destination, host.command,
      ]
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
      let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      process.waitUntilExit()
      self?.queue.async {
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
        let chunk = reading.availableData
        if chunk.isEmpty {
          break
        }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          let line = buffer[buffer.startIndex..<newline]
          buffer.removeSubrange(buffer.startIndex...newline)
          if let message = MeshMessage.parse(Data(line)) {
            self?.queue.async { self?.received(message, on: link) }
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
    case .event where message.from != name:
      deliver(message)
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

  /// Hands `message`, an event, to `onEvent`, its reply sent back to where it came from.
  private func deliver(_ message: MeshMessage) {
    guard let event = message.event, let onEvent else {
      return
    }
    var replied = false
    onEvent(event, message.arguments ?? [], message.from) { [weak self] arguments in
      self?.queue.async {
        guard let self, !replied, message.from != self.name else {
          return
        }
        replied = true
        self.originate(
          MeshMessage(kind: .reply, from: self.name, arguments: arguments, replyTo: message.id, to: message.from))
      }
    }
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
