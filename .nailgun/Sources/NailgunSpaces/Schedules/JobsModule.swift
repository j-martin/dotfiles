import AppKit
import NailgunCore
import NailgunFoundation
import NailgunHerdr
import NailgunKit

/// Runs the jobs of the `jobs` setting on their schedule, in the local time zone: a shell command in the background,
/// logged under `jobs`, or in a new Herdr tab when `interactive`, or a nailgun action. A run due while the Mac is
/// locked waits for the unlock; one missed by more than two minutes, e.g. while locked or asleep, is asked about once
/// unlocked (run then without asking with `confirm: never`), as is one due while the Mac is in use unless its `confirm`
/// says otherwise.
///
/// Actions: `jobs.pick` picks a job to run now, `jobs.run <name>` runs one now.
package final class JobsModule: Module {
  package static let name = "jobs"

  /// The last run of each job, by name.
  /// The JSON file the last runs were saved in before the `NailgunStore` (its `jobs` document), imported once.
  static let legacyStatePath = Paths.expand("~/.local/share/nailgun/jobs.json")

  private static let tickInterval: TimeInterval = 30
  private static let busyIdleSeconds: TimeInterval = 5 * 60
  private static let laterDelay: TimeInterval = 60 * 60
  private static let commandTimeout: TimeInterval = 60 * 60

  private let context: ModuleContext
  private let herdr: HerdrClient
  private let herdrQueue = DispatchQueue(label: "nailgun.jobs.herdr")
  private var jobs: [Job] = []
  private var lastRuns: [String: Date] = [:]
  private var snoozedUntil: [String: Date] = [:]
  private var running: Set<String> = []
  private var asking = false
  private var loggedJobCount: Int?
  private var timer: Timer?
  private var observers: [NSObjectProtocol] = []

  package required init(context: ModuleContext) {
    self.context = context
    herdr = HerdrClient { message, level in Output.log(message, level: level, logger: Self.name) }
  }

  package func start() {
    lastRuns = Self.loadState()
    reload()
    context.settings.onChange { [weak self] in self?.reload() }
    context.automation.register("jobs.pick") { [weak self] _ in self?.pick() }
    let list = MeshEventInfo(
      event: "jobs.list", summary: "Lists the jobs of the jobs setting, which jobs.run runs.", reply: "Their names")
    context.mesh.handle(list) { [weak self] _, _, reply in reply(self?.jobs.map(\.name) ?? []) }
    context.automation.register("jobs.run") { [weak self] arguments in
      guard let self, case .string(let name)? = arguments.first else {
        Alert.show("jobs.run takes a job name")
        return
      }
      guard let job = self.jobs.first(where: { $0.name == name }) else {
        Alert.show("No job named \(name)")
        return
      }
      self.run(job)
    }
    timer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
      self?.tick()
    }
    observers.append(
      DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
      ) { [weak self] _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.tick() }
      })
  }

  /// Reads the jobs again, a new one starting from now, forgetting the removed ones.
  private func reload() {
    jobs = context.settings.value("jobs", as: [Job].self) ?? []
    let names = Set(jobs.map(\.name))
    lastRuns = lastRuns.filter { names.contains($0.key) }
    let now = Date()
    for job in jobs where lastRuns[job.name] == nil {
      lastRuns[job.name] = now
    }
    saveState()
    if jobs.count != loggedJobCount {
      context.log("\(jobs.count) jobs", logger: Self.name)
      loggedJobCount = jobs.count
    }
  }

  private func tick() {
    let now = Date()
    let locked = Self.isLocked
    let busy = !locked && Self.idleSeconds < Self.busyIdleSeconds
    for job in jobs where !running.contains(job.name) {
      if let until = snoozedUntil[job.name], until > now {
        continue
      }
      let plan = JobPlanner.plan(
        job, lastRun: lastRuns[job.name] ?? now, now: now, calendar: .current, locked: locked, busy: busy)
      switch plan {
      case .wait:
        continue
      case .run:
        run(job)
      case .ask(let scheduled, let missed):
        guard !asking else {
          continue
        }
        ask(job, scheduled: scheduled, missed: missed)
      }
    }
  }

  /// Asks whether to run `job` now, skip this run, or ask again in an hour, also on cancel.
  private func ask(_ job: Job, scheduled: Date, missed: Bool) {
    asking = true
    let time = DateFormatter.localizedString(from: scheduled, dateStyle: .none, timeStyle: .short)
    let reason = missed ? "missed its \(time) run" : "is due (\(time))"
    Picker.shared.show(
      PickerRequest(
        placeholder: "Job \(job.name) \(reason)",
        rows: { _ in
          [
            PickerRow(text: "Run it now", subText: Self.describe(job.work), id: 0),
            PickerRow(text: "Skip this run", id: 1),
            PickerRow(text: "Ask again in an hour", id: 2),
          ]
        },
        onChoose: { [weak self] row, _ in
          guard let self else {
            return
          }
          self.asking = false
          switch row?.id {
          case 0:
            self.run(job)
          case 1:
            self.markRun(job)
            self.context.log("Skipped \(job.name)", logger: Self.name)
          default:
            self.snoozedUntil[job.name] = Date().addingTimeInterval(Self.laterDelay)
          }
        }))
  }

  /// Picks a job to run now.
  private func pick() {
    guard !jobs.isEmpty else {
      Alert.show("No jobs in nailgun.yaml")
      return
    }
    let jobs = self.jobs
    Picker.shared.show(
      PickerRequest(
        placeholder: "Run a job now",
        rows: { query in
          jobs.enumerated()
            .filter { FuzzyMatcher.matches($0.element.name, query: query) }
            .map { PickerRow(text: $0.element.name, subText: Self.describe($0.element.work), id: $0.offset) }
        },
        onChoose: { [weak self] row, _ in
          guard let self, let row else {
            return
          }
          self.run(jobs[row.id])
        }))
  }

  private func markRun(_ job: Job) {
    snoozedUntil[job.name] = nil
    lastRuns[job.name] = Date()
    saveState()
  }

  private func run(_ job: Job) {
    markRun(job)
    context.log("Running \(job.name)", logger: Self.name)
    switch job.work {
    case .action(let name, let arguments):
      context.automation.run(action: name, arguments: arguments)
    case .command(let command, interactive: true):
      openInHerdr(job, command: command)
    case .command(let command, interactive: false):
      running.insert(job.name)
      ScheduleProcess.run(executable: "/bin/zsh", arguments: ["-c", command], timeout: Self.commandTimeout) {
        [weak self] result in
        guard let self else {
          return
        }
        self.running.remove(job.name)
        let output = ScheduleOutput.trimmed(result.output)
        if result.status != 0 {
          let reason = result.timedOut ? "timed out, " : ""
          self.context.log(
            "\(job.name) failed (\(reason)\(result.status)): \(output)", level: "error", logger: Self.name)
          Alert.show("Job \(job.name) failed, see logs", seconds: 4)
          return
        }
        self.context.log("\(job.name): \(output)", logger: Self.name)
      }
    }
  }

  /// Runs `command` from the home directory in a new tab of the Herdr space of `catchall`, where jm-space would move it.
  private func openInHerdr(_ job: Job, command: String) {
    herdrQueue.async { [weak self] in
      guard let self else {
        return
      }
      let argv = ["/bin/zsh", "-ic", command]
      let catchall = try? SpaceStore(root: SpacesSettings.load().root).ensureCatchall()
      let output = catchall.flatMap { self.herdr.open(in: $0, directory: Paths.expand("~"), argv: argv) }
      DispatchQueue.main.async {
        if output == nil {
          Alert.show("Job \(job.name): could not open Herdr, see logs", seconds: 4)
        }
      }
    }
  }

  private static func describe(_ work: Job.Work) -> String {
    switch work {
    case .command(let command, let interactive):
      return interactive ? "in Herdr: \(command)" : command
    case .action(let name, _):
      return "action \(name)"
    }
  }

  private static var isLocked: Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
  }

  /// Seconds since the last keyboard or mouse event.
  private static var idleSeconds: TimeInterval {
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
  }

  /// Returns the last runs saved in the store.
  package static func loadState() -> [String: Date] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return (try? NailgunStore())?.read("jobs", as: [String: Date].self, legacy: legacyStatePath, decoder: decoder)
      ?? [:]
  }

  private func saveState() {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    do {
      try NailgunStore().write("jobs", lastRuns, encoder: encoder)
    } catch {
      context.log("Could not save the jobs' last runs: \(error)", level: "error", logger: Self.name)
    }
  }
}
