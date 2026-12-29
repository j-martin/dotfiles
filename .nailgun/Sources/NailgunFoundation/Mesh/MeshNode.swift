import Foundation
import MeshCore

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// This machine's node of the mesh: it listens at `MeshSettings.socketPath`, where `mesh serve` brings the ssh
/// connections of the other machines' nodes, `mesh status` asks it how the mesh is and `mesh send` sends an event, and
/// it connects to each host of the setting over ssh, with this machine's key for it, again every `retrySeconds` while
/// down, and keeps the Herdr machines of the mesh to those it reaches (`herdr`) as the links change and with each
/// try. Its `MeshRouter` routes the messages of every link; the node carries them, its state on the router's queue.
public final class MeshNode: @unchecked Sendable {
  public typealias EventHandler = MeshRouter.EventHandler
  public typealias Reply = MeshRouter.Reply

  /// See `MeshRouter.commandRequestSeconds`.
  public static let commandRequestSeconds = MeshRouter.commandRequestSeconds

  public let settings: MeshSettings
  public var name: String { settings.name }
  /// Called with each event another machine sends.
  public var onEvent: EventHandler? {
    get { router.onEvent }
    set { router.onEvent = newValue }
  }
  /// Called when the links change, on the node's queue.
  public var onChange: (() -> Void)?
  /// Keeps the Herdr machines of the mesh to those it reaches, nil where Herdr is not.
  public var herdr: HerdrMeshSync?

  private let router: MeshRouter
  private let socketPath: String
  private let retrySeconds: Int
  private let log: (String, String) -> Void
  private var queue: DispatchQueue { router.queue }
  /// Why the reverse port of a host's link did not open, by host, until it links again.
  private var forwardFailures: [String: String] = [:]
  /// The hosts whose reverse port is being asked for again.
  private var reforwarding: Set<String> = []
  /// The index in its `addresses` of the address each host is linked to, by host, the next one tried once a link
  /// closes before it linked.
  private var addressIndex: [String: Int] = [:]
  /// The addresses of each host that answered on its ssh port when its link last opened, the quickest first: those
  /// tried next once the link closes before it linked.
  private var answering: [String: [String]] = [:]
  /// The hosts linked since their link was opened.
  private var linkedSinceConnect: Set<String> = []
  /// The addresses the machines told (`MeshAddresses`), tried after a host's own.
  private var learned = MeshAddresses.learned()
  /// The machines asked their addresses since they joined.
  private var askedAddresses: Set<String> = []
  private var listener: Int32 = -1
  private var timer: DispatchSourceTimer?
  private var stopped = false
  /// The node's own ssh server, the reverse ports of its links lead to, nil when they lead to the system's.
  private let sshd: MeshSSHD?
  /// The port of the ssh server the reverse ports lead to.
  private var sshPort: Int { sshd?.port ?? 22 }
  /// Where `herdr` runs `hc`, off the router's queue.
  private let herdrQueue = DispatchQueue(label: "mesh.herdr")
  private let sshConfig: Bool

  /// - Parameter sshConfig: Whether it writes the mesh's ssh config (`MeshSSHConfig`), off for a node of the tests.
  /// - Parameter log: Logs a message at a level, e.g. `info`.
  public init(
    settings: MeshSettings, socketPath: String = MeshSettings.socketPath, retrySeconds: Int = 10,
    sshConfig: Bool = true, log: @escaping (String, String) -> Void
  ) {
    self.sshConfig = sshConfig
    self.settings = settings
    self.socketPath = socketPath
    self.retrySeconds = retrySeconds
    self.log = log
    sshd = settings.runsSSHD ? MeshSSHD(port: settings.sshPort, log: log) : nil
    router = MeshRouter(name: settings.name, log: log)
    router.decorateStatus = { [weak self] status in
      status.tunnels = self?.meshTunnels()
    }
    router.onChange = { [weak self] in
      if let self {
        self.linkedSinceConnect.formUnion(self.router.linkedNames)
      }
      self?.checkHerdr()
      self?.askAddresses()
      self?.onChange?()
    }
    router.describe(MeshAddresses.info)
  }

  /// Asks the machines of the hosts that joined the mesh their addresses, keeping what they tell. On the queue.
  private func askAddresses() {
    let reachable = Set(router.currentStatus().machines.keys)
    askedAddresses.formIntersection(reachable)
    for host in settings.hosts where reachable.contains(host.name) && !askedAddresses.contains(host.name) {
      askedAddresses.insert(host.name)
      router.request(MeshAddresses.event, to: host.name, timeout: 30) { [weak self] replies in
        // Called on the queue.
        guard let told = replies.first(where: { $0.from == host.name })?.arguments, !told.isEmpty else {
          return
        }
        self?.learned[host.name] = MeshAddresses.merge(told, after: self?.learned[host.name] ?? [])
        if MeshAddresses.learn(host.name, told) {
          self?.log("Mesh: \(host.name) may be reached at \(told.joined(separator: ", "))", "info")
        }
      }
    }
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
    sshd?.start()
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: .seconds(retrySeconds))
    timer.setEventHandler { [weak self] in
      self?.connectHosts()
      self?.checkHerdr()
    }
    timer.resume()
    self.timer = timer
    log("Mesh node \(name) listening at \(socketPath), \(settings.hosts.count) hosts", "info")
  }

  /// Closes the links and the socket.
  public func stop() {
    sshd?.stop()
    queue.sync {
      stopped = true
      timer?.cancel()
      router.closeAll()
      if listener >= 0 {
        shutdown(listener, Int32(SHUT_RDWR))
        Foundation.close(listener)
        unlink(socketPath)
      }
    }
  }

  /// Sends `event` to every other machine, or only `machine`.
  public func send(_ event: String, arguments: [String] = [], to machine: String? = nil) {
    router.send(event, arguments: arguments, to: machine)
  }

  /// Sends `event` to every other machine, or only `machine`, then calls `completion` on the node's queue with their
  /// replies, once every machine reachable replied or after `timeout` seconds; at once with none when no machine is
  /// reachable.
  public func request(
    _ event: String, arguments: [String] = [], to machine: String? = nil, timeout: Double,
    completion: @escaping @Sendable ([Reply]) -> Void
  ) {
    router.request(event, arguments: arguments, to: machine, timeout: timeout, completion: completion)
  }

  /// Returns how the mesh is.
  public func status() -> MeshStatus {
    return router.status()
  }

  /// Tells the other machines this one handles `info`'s event, when they ask (`MeshRouter.eventsEvent`).
  public func describe(_ info: MeshEventInfo) {
    router.describe(info)
  }

  /// How long the Herdr check waits for the machines to tell their tunnels open.
  static let accessSeconds = 2.0

  /// Checks the Herdr machines against the mesh as it now is and the tunnels the machines open here, in the
  /// background. On the queue.
  private func checkHerdr() {
    guard !stopped, herdr != nil || sshConfig else {
      return
    }
    let herdr = herdr
    let sshConfig = sshConfig
    let status = router.currentStatus()
    let hosts = settings.hosts
    router.request(MeshRouter.accessEvent, timeout: Self.accessSeconds) { [weak self] replies in
      let messages = replies.map { MeshMessage(kind: .reply, from: $0.from, arguments: $0.arguments) }
      let routes = MeshStatus.routes(from: messages)
      let tunnelsHere = MeshStatus.reach(from: messages, here: status.name)
      let hostKeys = MeshStatus.hostKeys(from: messages, here: status.name)
      self?.herdrQueue.async { [weak self] in
        do {
          if sshConfig, try MeshSSHConfig.write(here: status.name, hosts: hosts, routes: routes) {
            self?.log("Wrote the ssh config of the mesh, \(routes.count) tunnels", "info")
          }
        } catch {
          self?.log("Could not write the ssh config of the mesh: \(error)", "error")
        }
        guard let herdr else {
          return
        }
        var reach = tunnelsHere
        let direct = Set(hosts.map(\.name))
        for (machine, route) in routes
        where route.hub != status.name && reach[machine] == nil && !direct.contains(machine)
          && machine != status.name
        {
          reach[machine] = MeshSSHConfig.alias(machine)
        }
        do {
          try herdr.check(status, reach: reach, hostKeys: hostKeys)
        } catch {
          self?.log("Could not check the Herdr machines: \(error)", "error")
        }
      }
    }
  }

  /// The reverse tunnels the links to the hosts with a `reversePort` carry. On the queue.
  private func meshTunnels() -> [SSHTunnel] {
    let linked = router.linkedHosts
    return settings.hosts.compactMap { host in
      guard let port = host.reversePort, linked.contains(host.name) else {
        return nil
      }
      return SSHTunnel(
        host: host.name, port: port, mesh: true, failure: forwardFailures[host.name],
        machine: router.machine(linkedTo: host.name), user: NSUserName(), hostKey: sshd?.publicKey)
    }
  }

  // MARK: Links

  /// Opens a link over ssh to each host with none.
  private func connectHosts() {
    guard !stopped else {
      return
    }
    let linked = router.linkedNames
    for host in settings.hosts where !linked.contains(host.name) && host.name != name {
      connect(host)
    }
    for host in settings.hosts where linked.contains(host.name) && forwardFailures[host.name] != nil {
      reforward(host)
    }
  }

  /// Asks the link to `host`, up, to forward its reverse port again, after it failed, e.g. held there by the session
  /// of a link gone but not ended there yet. On the queue.
  private func reforward(_ host: MeshSettings.Host) {
    let key = SSHHostKey(host: host.destination, options: host.options)
    let controlPath = MeshSettings.Host.controlPath(name: host.name, socketPath: socketPath)
    guard !reforwarding.contains(host.name),
      let cancel = host.forwardArguments(
        "cancel", connectOptions: key.connectOptions, controlPath: controlPath, sshPort: sshPort),
      let forward = host.forwardArguments(
        "forward", connectOptions: key.connectOptions, controlPath: controlPath, sshPort: sshPort)
    else {
      return
    }
    reforwarding.insert(host.name)
    let ssh = Shell.which("ssh") ?? "/usr/bin/ssh"
    let name = host.name
    DispatchQueue.global().async { [weak self] in
      _ = try? Shell.capture(ssh, cancel, timeout: 20)
      let result = try? Shell.capture(ssh, forward, timeout: 20)
      self?.queue.async { [weak self] in
        guard let self else {
          return
        }
        self.reforwarding.remove(name)
        guard result?.status == 0, self.forwardFailures[name] != nil, self.router.linkedNames.contains(name) else {
          return
        }
        self.forwardFailures[name] = nil
        self.log("Mesh link to \(name): its reverse port \(host.reversePort ?? 0) is open again", "info")
      }
    }
  }

  private func connect(_ host: MeshSettings.Host) {
    let key = SSHHostKey(host: host.destination, options: host.options)
    guard key.isReady else {
      router.setDown(host.name, "not paired: \(SSHHostKey.pairHint(host.destination))")
      return
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Shell.which("ssh") ?? "/usr/bin/ssh")
    let user = ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.userName
    let controlPath = MeshSettings.Host.controlPath(name: host.name, socketPath: socketPath)
    if FileManager.default.fileExists(atPath: controlPath) {
      // The link of a node gone, e.g. before the daemon restarted, kept by the connections through its reverse port,
      // e.g. a session from there: it gives up the port, for this link to ask for it, its connections kept until
      // they end, then it exits. ssh cancels only the very forward it has, which led to the system's server (22)
      // before the node had its own.
      for port in Set([sshPort, 22]).sorted() {
        if let cancel = host.forwardArguments(
          "cancel", connectOptions: key.connectOptions, controlPath: controlPath, sshPort: port)
        {
          _ = try? Shell.capture(Shell.which("ssh") ?? "/usr/bin/ssh", cancel, timeout: 5)
        }
      }
      unlink(controlPath)
    }
    let addresses = MeshAddresses.addresses(of: host, learned: learned)
    let index = (addressIndex[host.name] ?? 0) % addresses.count
    let address = addresses[index]
    linkedSinceConnect.remove(host.name)
    process.arguments = host.linkArguments(
      connectOptions: key.connectOptions, user: user, controlPath: controlPath, sshPort: sshPort, address: address)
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
      router.setDown(host.name, "ssh did not start: \(error)")
      return
    }
    probe(host, addresses.filter { $0 != address })
    let writing = input.fileHandleForWriting
    let link = MeshLink(
      host: host.name, write: { try writing.write(contentsOf: $0) },
      close: {
        try? writing.close()
        process.terminate()
      })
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
        let at = addresses.count > 1 ? " (at \(address))" : ""
        self.router.setDown(name, String(reason.suffix(300)) + at)
        self.log("Mesh link to \(name) closed\(at): \(reason)", "info")
        if addresses.count > 1, !self.linkedSinceConnect.contains(name) {
          let next = MeshAddresses.next(
            after: index, in: addresses, answering: self.answering[name] ?? [])
          self.addressIndex[name] = next
          self.log("Mesh link to \(name): trying \(addresses[next]) next", "info")
        }
      }
    }.start()
    open(link, reading: output.fileHandleForReading)
  }

  /// Tries `addresses` of `host` on its ssh port at once, off the queue, and keeps those answering, the quickest
  /// first, for the link to try next should it fail at the address it opened at.
  private func probe(_ host: MeshSettings.Host, _ addresses: [String]) {
    guard !addresses.isEmpty else {
      answering[host.name] = []
      return
    }
    let port = host.sshPort
    let name = host.name
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let answered = MeshAddresses.answering(addresses, port: port)
      self?.queue.async { [weak self] in
        self?.answering[name] = answered
      }
    }
  }

  /// Takes a connection to the socket, from `mesh serve` or another `mesh` command.
  private func adopt(_ connection: Int32) {
    let handle = FileHandle(fileDescriptor: connection, closeOnDealloc: false)
    let link = MeshLink(
      host: nil, write: { try handle.write(contentsOf: $0) },
      close: { shutdown(connection, Int32(SHUT_RDWR)) })
    open(link, reading: handle, closing: connection)
  }

  /// Attaches `link` to the router, and hands it the lines read until it closes. On the queue.
  private func open(_ link: MeshLink, reading: FileHandle, closing descriptor: Int32? = nil) {
    router.attach(link)
    let router = router
    Thread {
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
        buffer.append(contentsOf: bytes[0..<count])
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          let line = buffer[buffer.startIndex..<newline]
          buffer.removeSubrange(buffer.startIndex...newline)
          router.receive(Data(line), on: link)
        }
      }
      router.queue.async {
        router.detach(link) {
          if let descriptor {
            Foundation.close(descriptor)
          }
        }
      }
    }.start()
  }
}
