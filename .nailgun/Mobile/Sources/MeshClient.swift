import Foundation
import MeshCore
import Observation
import UIKit

/// The device's node of the mesh: links to every host it knows over SSH, relinks them every 30 seconds and when the
/// app comes back, sends events and requests, and answers the events of the other machines.
@MainActor
@Observable
final class MeshClient {
  /// An event another machine sent the device.
  struct Received: Identifiable {
    let id = UUID()
    let date: Date
    let event: String
    let arguments: [String]
    let from: String
  }

  /// A line of the log shown in the app.
  struct LogLine: Identifiable {
    let id = UUID()
    let date: Date
    let level: String
    let text: String
  }

  /// How long a request waits for its replies.
  static let requestSeconds = 30.0
  private static let relinkSeconds = 30.0
  private static let keptLines = 200
  private static let hostsKey = "hosts"
  private static let nameKey = "deviceName"

  private(set) var status: MeshStatus
  private(set) var received: [Received] = []
  private(set) var log: [LogLine] = []
  /// Why the device has no SSH key, when it could not be made.
  private(set) var keyFailure: String?
  var hosts: [MeshHost] {
    didSet {
      save(hosts, as: Self.hostsKey)
      for host in oldValue where !hosts.contains(host) {
        connections[host.id]?.close()
      }
      relink()
    }
  }
  /// The device's name in the mesh.
  var name: String {
    didSet {
      guard name != oldValue, !name.isEmpty else {
        return
      }
      UserDefaults.standard.set(name, forKey: Self.nameKey)
      restart()
    }
  }

  let knownHosts = KnownHosts()
  private let key: DeviceKey?
  private let transport: SSHMeshTransport
  private var router: MeshRouter
  private var connections: [UUID: SSHMeshConnection] = [:]
  private var timer: Timer?
  private let sink = LogSink()

  init() {
    let name = UserDefaults.standard.string(forKey: Self.nameKey) ?? Self.defaultName
    self.name = name
    hosts = Self.load([MeshHost].self, as: Self.hostsKey) ?? []
    transport = SSHMeshTransport(knownHosts: knownHosts)
    router = MeshRouter(name: name, log: sink.write)
    status = MeshStatus(name: name, links: [], machines: [:], down: [:])
    do {
      key = try DeviceKey.load()
    } catch {
      key = nil
      keyFailure = "\(error)"
    }
    sink.client = self
    wire(router)
  }

  /// The line to add to `~/.ssh/authorized_keys` on each host.
  var authorizedKey: String? {
    return key?.authorizedKey(comment: "nailgun@\(name)")
  }

  /// The other machines reachable, sorted.
  var machines: [String] {
    return status.machines.keys.filter { $0 != name }.sorted()
  }

  /// Links the hosts now, then every 30 seconds.
  func start() {
    relink()
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: Self.relinkSeconds, repeats: true) { _ in
      MainActor.assumeIsolated { self.relink() }
    }
  }

  /// Ends every link, e.g. as the app goes to the background.
  func stop() {
    timer?.invalidate()
    timer = nil
    for connection in connections.values {
      connection.close()
    }
  }

  /// Sends `event` to every other machine.
  func send(_ event: String, arguments: [String]) {
    router.send(event, arguments: arguments)
    write("Sent \(([event] + arguments).joined(separator: " "))", level: "info")
  }

  /// Sends `event` to every other machine, or `machine`, then calls `done` with their replies.
  func request(
    _ event: String, arguments: [String], to machine: String?, done: @escaping @MainActor ([MeshRouter.Reply]) -> Void
  ) {
    router.request(event, arguments: arguments, to: machine, timeout: Self.requestSeconds) { replies in
      Task { @MainActor in done(replies) }
    }
  }

  /// Links the hosts that have no link nor one opening.
  func relink() {
    guard let key else {
      return
    }
    let wanted = Set(hosts.filter(\.isComplete).map(\.id))
    for (id, connection) in connections where !wanted.contains(id) {
      connection.close()
    }
    for host in hosts where host.isComplete && connections[host.id] == nil {
      write("Linking \(host.name) at \(host.address)", level: "debug")
      let router = router
      connections[host.id] = transport.connect(host, key: key, router: router) { reason in
        router.queue.async { router.setDown(host.name, reason) }
        Task { @MainActor in self.ended(host, reason: reason, router: router) }
      }
    }
  }

  /// Signs in to `host` as `user` with `password`, used this once and never kept, to add the device's key to its
  /// `~/.ssh/authorized_keys`, then links it with that key as `user`.
  func installKey(on host: MeshHost, user: String, password: String) async throws {
    guard let key = authorizedKey else {
      throw MeshFailure(description: keyFailure ?? "This device has no SSH key")
    }
    try await transport.run(Self.addKeyCommand(key), on: host, user: user, password: password)
    write("Installed this device's key for \(user) on \(host.name)", level: "info")
    if let index = hosts.firstIndex(where: { $0.id == host.id }), hosts[index].user != user {
      hosts[index].user = user
    }
    connections[host.id]?.close()
    relink()
  }

  /// The shell command adding `key`, an `authorized_keys` line, unless its key is there already.
  static func addKeyCommand(_ key: String) -> String {
    let file = "~/.ssh/authorized_keys"
    let keyOnly = key.split(separator: " ").prefix(2).joined(separator: " ")
    return [
      "umask 077", "mkdir -p ~/.ssh", "touch \(file)",
      "{ grep -qF \(quoted(keyOnly)) \(file) || { [ -z \"$(tail -c 1 \(file))\" ] || echo >> \(file);"
        + " printf '%s\\n' \(quoted(key)) >> \(file); }; }",
    ].joined(separator: " && ")
  }

  private static func quoted(_ text: String) -> String {
    return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// Forgets the host key of `host`, to trust the one it presents next.
  func forgetHostKey(of host: MeshHost) {
    knownHosts.forget(host.endpoint)
    write("Forgot the host key of \(host.endpoint)", level: "info")
  }

  private func ended(_ host: MeshHost, reason: String?, router: MeshRouter) {
    guard router === self.router else {
      return
    }
    connections[host.id] = nil
    write("Link to \(host.name) ended" + (reason.map { ": \($0)" } ?? ""), level: reason == nil ? "info" : "error")
    refresh()
  }

  private func restart() {
    let old = router
    for connection in connections.values {
      connection.close()
    }
    connections = [:]
    old.queue.async { old.closeAll() }
    router = MeshRouter(name: name, log: sink.write)
    wire(router)
    refresh()
    relink()
  }

  private func wire(_ router: MeshRouter) {
    router.onEvent = { event, arguments, from, session in
      session.reply([])
      Task { @MainActor in self.receive(event, arguments: arguments, from: from) }
    }
    router.onChange = {
      Task { @MainActor in self.refresh() }
    }
  }

  private func refresh() {
    let router = router
    router.queue.async {
      let status = router.currentStatus()
      Task { @MainActor in
        if router === self.router {
          self.status = status
        }
      }
    }
  }

  private func receive(_ event: String, arguments: [String], from: String) {
    received.insert(Received(date: Date(), event: event, arguments: arguments, from: from), at: 0)
    received = Array(received.prefix(Self.keptLines))
  }

  fileprivate func write(_ text: String, level: String) {
    log.insert(LogLine(date: Date(), level: level, text: text), at: 0)
    log = Array(log.prefix(Self.keptLines))
  }

  private static var defaultName: String {
    return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
  }

  private func save<T: Encodable>(_ value: T, as key: String) {
    UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
  }

  private static func load<T: Decodable>(_ type: T.Type, as key: String) -> T? {
    return UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }
}

/// Hands the router's log to the client, from any thread.
private final class LogSink: @unchecked Sendable {
  @MainActor weak var client: MeshClient?

  func write(_ text: String, _ level: String) {
    Task { @MainActor in self.client?.write(text, level: level) }
  }
}
