import AppIntents
import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// Locks every Mac of the mesh, as `nailgun utils lock --mesh` does.
struct LockEveryMacIntent: AppIntent {
  static let title: LocalizedStringResource = "Lock All Macs"
  static let description = IntentDescription("Locks the screen of every Mac of the mesh, this one last.")

  /// Sends the lock to the mesh, then locks this Mac.
  func perform() async throws -> some IntentResult & ProvidesDialog {
    try? MeshCLI.send(ScreenLock.action, arguments: [])
    try ScreenLock.lock()
    return .result(dialog: "Locked every machine")
  }
}

/// Pauses the media of every machine of the mesh, as `nailgun media pause --mesh` does.
struct PauseMediaIntent: AppIntent {
  static let title: LocalizedStringResource = "Pause Media Everywhere"
  static let description = IntentDescription("Pauses every player of every machine of the mesh.")

  /// Pauses every machine's players.
  func perform() async throws -> some IntentResult & ProvidesDialog {
    try MediaCommand.pause(mesh: true)
    return .result(dialog: "Paused the media everywhere")
  }
}

/// Resumes the media on the machine that paused last, as `nailgun media resume --mesh` does.
struct ResumeMediaIntent: AppIntent {
  static let title: LocalizedStringResource = "Resume Media"
  static let description = IntentDescription("Resumes what the last pause paused, on the machine that paused last.")

  /// Resumes on the machine that paused last.
  func perform() async throws -> some IntentResult & ProvidesDialog {
    try MediaCommand.resume(mesh: true)
    return .result(dialog: "Resumed the media")
  }
}

/// An action of `MeshAction.all`, which the machines of the mesh run.
struct MeshActionEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mesh Action"
  static let defaultQuery = MeshActionQuery()

  var id: String
  var summary: String

  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(id)", subtitle: "\(summary)")
  }

  init(_ action: MeshAction) {
    id = action.action
    summary = action.summary
  }
}

/// Finds the actions of `MeshAction.all`.
struct MeshActionQuery: EntityStringQuery {
  /// The actions named `identifiers`.
  func entities(for identifiers: [String]) async throws -> [MeshActionEntity] {
    return MeshAction.all.filter { identifiers.contains($0.action) }.map(MeshActionEntity.init)
  }

  /// The actions matching `string`.
  func entities(matching string: String) async throws -> [MeshActionEntity] {
    return MeshAction.all.filter { FuzzyMatcher.matches($0.action, query: string) }.map(MeshActionEntity.init)
  }

  /// Every action.
  func suggestedEntities() async throws -> [MeshActionEntity] {
    return MeshAction.all.map(MeshActionEntity.init)
  }
}

/// Sends a mesh action to a machine, or to every machine, as `nailgun mesh send [--machine m] <event> [args]` does.
struct RunMeshActionIntent: AppIntent {
  static let title: LocalizedStringResource = "Run a Mesh Action"
  static let description = IntentDescription("Runs an action on a machine of the mesh, or on every machine.")

  @Parameter(title: "Action")
  var action: MeshActionEntity

  @Parameter(title: "Machine", description: "The machine's name, every machine when empty")
  var machine: String?

  @Parameter(title: "Argument", description: "The action's argument, e.g. a volume or a job's name")
  var argument: String?

  static var parameterSummary: some ParameterSummary {
    Summary("Run \(\.$action) on \(\.$machine) with \(\.$argument)")
  }

  /// Sends the action through this machine's node.
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let name = machine?.trimmingCharacters(in: .whitespaces) ?? ""
    let target = name.isEmpty ? nil : try MeshCLI.meshMachine(named: name)
    let arguments = (argument ?? "").isEmpty ? [] : [argument ?? ""]
    try MeshCLI.send(action.id, arguments: arguments, to: target)
    return .result(dialog: "Sent \(action.id) to \(target ?? "every machine")")
  }
}

/// The phrases Siri and Shortcuts offer for nailgun's intents.
struct NailgunShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LockEveryMacIntent(),
      phrases: [
        "\(.applicationName) lock everything", "Lock my Macs with \(.applicationName)",
        "Lock everything with \(.applicationName)",
      ],
      shortTitle: "Lock All Macs", systemImageName: "lock")
    AppShortcut(
      intent: PauseMediaIntent(),
      phrases: ["\(.applicationName) pause everything", "Pause everything with \(.applicationName)"],
      shortTitle: "Pause Media", systemImageName: "pause")
    AppShortcut(
      intent: ResumeMediaIntent(),
      phrases: ["\(.applicationName) resume", "Resume the media with \(.applicationName)"],
      shortTitle: "Resume Media", systemImageName: "play")
    AppShortcut(
      intent: RunMeshActionIntent(),
      phrases: ["Run a mesh action with \(.applicationName)"],
      shortTitle: "Run a Mesh Action", systemImageName: "point.3.connected.trianglepath.dotted")
  }
}
