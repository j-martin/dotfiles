import AppIntents
import MeshCore

/// Locks the screen of every Mac of the mesh, as the watch's Lock button does.
struct LockAllMachinesIntent: AppIntent {
  static let title: LocalizedStringResource = "Lock All Macs"
  static let description = IntentDescription("Locks the screen of every Mac of the mesh.")

  @Dependency private var client: MeshClient

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let text = await client.whileLinked("Siri lock") { client.lockEverywhere() }
    return .result(dialog: "\(text)")
  }
}

/// Pauses every player of every machine of the mesh, the device's too.
struct PauseMediaIntent: AppIntent {
  static let title: LocalizedStringResource = "Pause Media Everywhere"
  static let description = IntentDescription("Pauses what plays on every machine of the mesh.")

  @Dependency private var client: MeshClient

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let text = await client.whileLinked("Siri pause") {
      let paused = await withCheckedContinuation { continuation in
        client.pauseEverywhere { continuation.resume(returning: $0) }
      }
      return MediaMesh.pausedSummary(paused) ?? "Nothing playing"
    }
    return .result(dialog: "\(text)")
  }
}

/// Resumes the media on the machine that paused last (`MediaMesh.choose`).
struct ResumeMediaIntent: AppIntent {
  static let title: LocalizedStringResource = "Resume Media"
  static let description = IntentDescription("Resumes what the last pause paused, on the machine that paused last.")

  @Dependency private var client: MeshClient

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let text = await client.whileLinked("Siri resume") {
      let machine = await withCheckedContinuation { continuation in
        client.resumeOne { continuation.resume(returning: $0) }
      }
      return MediaMesh.resumedSummary(machine)
    }
    return .result(dialog: "\(text)")
  }
}

/// Sends an event the machines handle, e.g. `jobs.run`, to every machine or to one.
struct RunMeshActionIntent: AppIntent {
  static let title: LocalizedStringResource = "Run a Mesh Action"
  static let description = IntentDescription(
    "Sends an event the machines of the mesh handle, e.g. jobs.run, to every machine or to one.")

  @Parameter(title: "Action", optionsProvider: EventOptions())
  var event: String

  @Parameter(title: "Machine", description: "Empty for every machine", optionsProvider: MachineOptions())
  var machine: String?

  @Parameter(title: "Argument", description: "e.g. the job's name")
  var argument: String?

  static var parameterSummary: some ParameterSummary {
    Summary("Run \(\.$event) on \(\.$machine) with \(\.$argument)")
  }

  @Dependency private var client: MeshClient

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let arguments = [argument].compactMap { $0 }.filter { !$0.isEmpty }
    let target = machine.flatMap { $0.isEmpty ? nil : $0 }
    let text = await client.whileLinked("Siri \(event)") {
      client.run(event, arguments: arguments, on: target)
    }
    return .result(dialog: "\(text)")
  }

  /// The events the machines reachable handle, as the Send tab lists them.
  struct EventOptions: DynamicOptionsProvider {
    @Dependency private var client: MeshClient

    @MainActor
    func results() async throws -> [String] {
      _ = await client.whileLinked("Siri events") {
        client.loadEvents()
        while client.loadingEvents {
          try? await Task.sleep(for: .milliseconds(200))
        }
        return ""
      }
      return client.events.map(\.info.event).sorted()
    }
  }

  /// The machines of the mesh reachable now.
  struct MachineOptions: DynamicOptionsProvider {
    @Dependency private var client: MeshClient

    @MainActor
    func results() async throws -> [String] {
      _ = await client.whileLinked("Siri machines") { "" }
      return client.machines
    }
  }
}

/// The phrases Siri knows for the intents, each naming the app.
struct NailgunShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LockAllMachinesIntent(),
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
      shortTitle: "Run a Mesh Action", systemImageName: "paperplane")
  }
}
