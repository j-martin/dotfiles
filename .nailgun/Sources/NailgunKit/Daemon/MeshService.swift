import AppKit
import NailgunCore
import NailgunFoundation

/// This Mac's node of the mesh (see `MeshNode`), run unless stopped (`MeshNodeSwitch`), with the `mesh` setting, else
/// with no hosts so the other machines still link to it, and started again when it changes: modules send events to the other machines with it and `handle` theirs, on the
/// main thread.
package final class MeshService {
  /// Answers an event from another machine, with its arguments and the machine; `reply` answers it, once.
  package typealias Handler = (_ arguments: [String], _ from: String, _ reply: @escaping ([String]) -> Void) -> Void

  private let settings: Settings
  private var node: MeshNode?
  private var current: MeshSettings?
  private var handlers: [String: Handler] = [:]
  private var described: [MeshEventInfo] = []
  private var sessionHandlers: [String: (MeshSession) -> Void] = [:]
  /// The events not logged as they come, e.g. the keyboard and mouse events of `MeshInput`, many a second.
  private var quiet: Set<String> = []
  /// The machines joining and leaving the mesh, told with an alert, checked every `presenceSeconds`.
  private var presence = MeshPresence()
  private var presenceTimer: Timer?
  private static let presenceSeconds: TimeInterval = 5

  package init(settings: Settings) {
    self.settings = settings
  }

  /// Starts the node, and again when the setting changes.
  package func start() {
    restart()
    settings.onChange { [weak self] in self?.restart() }
  }

  /// Answers the event `info` describes, from the other machines, with `handler`, on the main thread; the other
  /// machines see the description when they ask what this one handles (`MeshRouter.eventsEvent`). A `quiet` event is
  /// not logged as it comes.
  package func handle(_ info: MeshEventInfo, quiet: Bool = false, _ handler: @escaping Handler) {
    handlers[info.event] = handler
    if quiet {
      self.quiet.insert(info.event)
    }
    described.append(info)
    node?.describe(info)
  }

  /// Answers the event `info` describes, from the other machines, with `handler`, called on the main thread with the
  /// session, which can show text and ask questions on the machine that sent it before replying.
  package func handleSession(_ info: MeshEventInfo, _ handler: @escaping (MeshSession) -> Void) {
    sessionHandlers[info.event] = handler
    described.append(info)
    node?.describe(info)
  }

  /// Sends `event` to the other machines, or only `machine`, nothing without a node.
  package func send(_ event: String, arguments: [String] = [], to machine: String? = nil) {
    node?.send(event, arguments: arguments, to: machine)
  }

  /// This machine's name in the mesh, nil without a node.
  package var name: String? {
    return node?.name
  }

  /// Sends `event` to the other machines, or only `machine`, then calls `completion` on the main thread with their
  /// replies, once all replied or after `timeout` seconds; at once with none without a node or a machine reachable.
  package func request(
    _ event: String, arguments: [String] = [], to machine: String? = nil, timeout: Double = 1.5,
    completion: @escaping ([MeshNode.Reply]) -> Void
  ) {
    guard let node else {
      completion([])
      return
    }
    node.request(event, arguments: arguments, to: machine, timeout: timeout) { replies in
      DispatchQueue.main.async { completion(replies) }
    }
  }

  /// Returns how the mesh is, nil without a node.
  package func status() -> MeshStatus? {
    return node?.status()
  }

  /// Whether the node was stopped (`mesh stop`).
  package var isStopped: Bool {
    return MeshNodeSwitch().isStopped
  }

  /// Stops the node, or starts it again, and keeps it so after a restart (`MeshNodeSwitch`).
  package func set(stopped: Bool) throws {
    try MeshNodeSwitch().set(stopped: stopped)
    restart(force: true)
  }

  /// Stops the node and starts it again with the setting, as it now is, unless it was stopped.
  package func restart(force: Bool = false) {
    let wanted = settings.value(MeshSettings.settingKey, as: MeshSettings.self) ?? MeshSettings()
    guard force || wanted != current else {
      return
    }
    node?.stop()
    node = nil
    presenceTimer?.invalidate()
    presence = MeshPresence()
    current = wanted
    if isStopped {
      Output.log("The mesh node is stopped here: `mesh start` starts it", level: "info", logger: "mesh")
      return
    }
    let node = MeshNode(settings: wanted) { message, level in
      Output.log(message, level: level, logger: "mesh")
    }
    node.onEvent = { [weak self] event, arguments, from, session in
      DispatchQueue.main.async {
        if self?.quiet.contains(event) != true {
          Output.log("Mesh event \(event) from \(from)", level: "info", logger: "mesh")
        }
        if let handler = self?.sessionHandlers[event] {
          handler(session)
          return
        }
        guard let handler = self?.handlers[event] else {
          Output.log("No handler of the mesh event \(event) from \(from)", level: "warning", logger: "mesh")
          return
        }
        handler(arguments, from, session.reply)
      }
    }
    for info in described {
      node.describe(info)
    }
    if Shell.has("hc") {
      node.herdr = HerdrMeshSync { Output.log($0, level: "info", logger: "mesh") }
    }
    do {
      try node.start()
      self.node = node
      presenceTimer = Timer.scheduledTimer(withTimeInterval: Self.presenceSeconds, repeats: true) { [weak self] _ in
        self?.checkPresence()
      }
    } catch {
      Output.log("Could not start the mesh node: \(error)", level: "error", logger: "mesh")
    }
  }

  /// Shows an alert for each machine that joined the mesh or left it since the last check, `status` read off the main
  /// thread.
  private func checkPresence() {
    guard let node else {
      return
    }
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let status = node.status()
      let reachable = Set(status.machines.keys).subtracting([status.name])
      DispatchQueue.main.async {
        guard let self, self.node === node else {
          return
        }
        for change in self.presence.update(reachable, at: Date()) {
          let message: String
          switch change {
          case .joined(let machine): message = "\(machine) joined the mesh"
          case .left(let machine): message = "\(machine) left the mesh"
          }
          Output.log(message, level: "info", logger: "mesh")
          Alert.show("📡 " + message)
        }
      }
    }
  }
}
