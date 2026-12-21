import AppKit
import NailgunCore
import StaplerCore

/// This Mac's node of the mesh (see `MeshNode`), run while the `mesh` setting exists and started again when it changes:
/// modules send events to the other machines with it and `handle` theirs, on the main thread.
final class MeshService {
  /// Answers an event from another machine, with its arguments and the machine; `reply` answers it, once.
  typealias Handler = (_ arguments: [String], _ from: String, _ reply: @escaping ([String]) -> Void) -> Void

  private let settings: Settings
  private var node: MeshNode?
  private var current: MeshSettings?
  private var handlers: [String: Handler] = [:]
  private var described: [MeshEventInfo] = []
  private var sessionHandlers: [String: (MeshSession) -> Void] = [:]

  init(settings: Settings) {
    self.settings = settings
  }

  /// Starts the node, and again when the setting changes.
  func start() {
    restart()
    settings.onChange { [weak self] in self?.restart() }
  }

  /// Answers the event `info` describes, from the other machines, with `handler`, on the main thread; the other
  /// machines see the description when they ask what this one handles (`MeshRouter.eventsEvent`).
  func handle(_ info: MeshEventInfo, _ handler: @escaping Handler) {
    handlers[info.event] = handler
    described.append(info)
    node?.describe(info)
  }

  /// Answers `event` from the other machines with `handler`, called on the main thread with the session, which can show
  /// text and ask questions on the machine that sent it before replying.
  func handleSession(_ event: String, _ handler: @escaping (MeshSession) -> Void) {
    sessionHandlers[event] = handler
  }

  /// Sends `event` to the other machines, nothing without a node.
  func send(_ event: String, arguments: [String] = []) {
    node?.send(event, arguments: arguments)
  }

  /// Sends `event` to the other machines, then calls `completion` on the main thread with their replies, once all
  /// replied or after `timeout` seconds; at once with none without a node or a machine reachable.
  func request(
    _ event: String, arguments: [String] = [], timeout: Double = 1.5, completion: @escaping ([MeshNode.Reply]) -> Void
  ) {
    guard let node else {
      completion([])
      return
    }
    node.request(event, arguments: arguments, timeout: timeout) { replies in
      DispatchQueue.main.async { completion(replies) }
    }
  }

  /// Returns how the mesh is, nil without a node.
  func status() -> MeshStatus? {
    return node?.status()
  }

  /// Stops the node and starts it again with the setting, as it now is.
  func restart(force: Bool = false) {
    let wanted = settings.value(MeshSettings.settingKey, as: MeshSettings.self)
    guard force || wanted != current else {
      return
    }
    node?.stop()
    node = nil
    current = wanted
    guard let wanted else {
      return
    }
    let node = MeshNode(settings: wanted) { message, level in
      Output.log(message, level: level, logger: "mesh")
    }
    node.onEvent = { [weak self] event, arguments, from, session in
      DispatchQueue.main.async {
        Output.log("Mesh event \(event) from \(from)", level: "info", logger: "mesh")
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
    do {
      try node.start()
      self.node = node
    } catch {
      Output.log("Could not start the mesh node: \(error)", level: "error", logger: "mesh")
    }
  }
}

/// The mesh's actions: its status in an alert, and reconnecting.
final class MeshModule: Module {
  static let name = "mesh"
  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.mesh.handleSession(MeshHomeSync.event) { session in
      Output.log("Syncing the dotfiles for \(session.from)", level: "info", logger: "mesh")
      MeshHomeSync.handle(session)
    }
    context.mesh.start()
    context.automation.register("mesh.syncOthers") { _ in Self.syncOthers() }
    context.automation.register("mesh.status") { [weak self] _ in self?.showStatus() }
    context.automation.register("mesh.reconnect") { [weak self] _ in
      self?.context.mesh.restart(force: true)
      Alert.show("Mesh - Reconnecting")
    }
  }

  /// Pulls the dotfiles on the other machines (`daemon mesh sync --others --pull-only`) in the background, then shows
  /// how it went.
  private static func syncOthers() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    Alert.show("Mesh - Pulling the dotfiles on the other machines…")
    ProcessRunner.start(
      binary, ["daemon", "mesh", "sync", "--others", "--pull-only"], timeout: MeshNode.commandRequestSeconds + 30
    ) { result in
      let output = (result.stdout + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
      Output.log("mesh sync --others: \(output)", level: result.succeeded ? "info" : "error", logger: "mesh")
      Alert.show("Mesh - " + (output.isEmpty ? "No other machine" : output), seconds: 8)
    }
  }

  private func showStatus() {
    guard var status = context.mesh.status() else {
      Alert.show("Mesh - No `mesh` setting in nailgun.yaml", seconds: 4)
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      status.tunnels = (status.tunnels ?? []) + SSHReverse.openTunnels()
      DispatchQueue.main.async { Alert.show("Mesh\n" + status.text(), seconds: 8) }
    }
  }
}
