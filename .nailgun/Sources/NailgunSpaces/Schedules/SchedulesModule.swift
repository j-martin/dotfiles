import Foundation
import NailgunCore
import NailgunKit

/// Runs `nailgun` subcommands periodically:
///
/// - `nailgun sync github-reviews` and `nailgun sync jira`, every 5 minutes, logged as `githubReviews` and
///   `jiraTickets`, the URLs of the pull requests and issues they find added to the clipboard history when missing,
///   below its latest entry so the clipboard is left alone. The first one ignores the repositories of the `githubIgnoredRepositories` setting, e.g. in
///   `~/.config/private/nailgun.yaml`.
/// - `nailgun sync all` on demand, the `schedules.syncAll` action (the menu bar's Sync Reminders and Spaces), logged
///   as `syncAll`.
/// - `nailgun snippets generate`, every 12 hours, logged as `snippetsGenerator`, and at start when the output
///   directory has no YAML files.
///
/// Settings: `remindersLists` (see `Settings.remindersList(for:)`), `remindersDryRun` (only log the changes), `remindersSyncInterval` (seconds, default 300) and
/// `snippetsGenerateInterval` (seconds, default 43200), both read at start.
package final class SchedulesModule: Module {
  package static let name = "schedules"

  private static let defaultSyncInterval: TimeInterval = 5 * 60
  private static let syncTimeout: TimeInterval = 2 * 60
  private static let syncAllTimeout: TimeInterval = 15 * 60
  private static let defaultGenerateInterval: TimeInterval = 12 * 60 * 60
  private static let generateTimeout: TimeInterval = 10 * 60
  private static let snippetsDirectory = Paths.expand("~/.local/share/nailgun/snippets")

  private let context: ModuleContext
  private var commands: [ScheduledCommand] = []

  package required init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    let syncInterval = context.settings.value("remindersSyncInterval", as: Double.self) ?? Self.defaultSyncInterval
    let settings = context.settings

    let github = scheduled(
      logger: "githubReviews", interval: syncInterval, timeout: Self.syncTimeout,
      arguments: {
        ScheduleOutput.syncArguments(
          "github-reviews", list: settings.remindersList(for: .github), dryRun: settings.remindersDryRun)
      })
    let jira = scheduled(
      logger: "jiraTickets", interval: syncInterval, timeout: Self.syncTimeout,
      enabled: { settings.value("atlassian", as: AtlassianSettings.self)?.isConfigured == true },
      arguments: {
        ScheduleOutput.syncArguments(
          "jira", list: settings.remindersList(for: .jira), dryRun: settings.remindersDryRun)
      })
    github.start()
    jira.start()
    let all = scheduled(logger: "syncAll", interval: 0, timeout: Self.syncAllTimeout, arguments: { ["sync", "all"] })
    context.automation.register("schedules.syncAll") { _ in all.run() }

    let generateInterval =
      context.settings.value("snippetsGenerateInterval", as: Double.self) ?? Self.defaultGenerateInterval
    let generator = scheduled(
      logger: "snippetsGenerator", interval: generateInterval, timeout: Self.generateTimeout,
      arguments: { ["snippets", "generate", "-output-dir", Self.snippetsDirectory] })
    generator.start(immediately: Self.isMissingSnippets)
    context.settings.onChange {
      let syncInterval = settings.value("remindersSyncInterval", as: Double.self) ?? Self.defaultSyncInterval
      github.reschedule(syncInterval)
      jira.reschedule(syncInterval)
      generator.reschedule(
        settings.value("snippetsGenerateInterval", as: Double.self) ?? Self.defaultGenerateInterval)
    }
  }

  private func scheduled(
    logger: String, interval: TimeInterval, timeout: TimeInterval, enabled: @escaping () -> Bool = { true },
    arguments: @escaping () -> [String]
  ) -> ScheduledCommand {
    let command = ScheduledCommand(
      context: context, logger: logger, interval: interval, timeout: timeout, enabled: enabled, arguments: arguments)
    commands.append(command)
    return command
  }

  /// Whether the generated snippets directory has no YAML files yet.
  private static var isMissingSnippets: Bool {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: snippetsDirectory)) ?? []
    return !ScheduleOutput.hasSnippetFiles(names)
  }
}

extension SchedulesModule {
  /// A `nailgun` subcommand run on a timer, never twice at once, its output logged.
  fileprivate final class ScheduledCommand {
    private let context: ModuleContext
    private let logger: String
    private var interval: TimeInterval
    private let timeout: TimeInterval
    private let enabled: () -> Bool
    private let arguments: () -> [String]
    private var timer: Timer?
    private var running = false

    init(
      context: ModuleContext, logger: String, interval: TimeInterval, timeout: TimeInterval,
      enabled: @escaping () -> Bool = { true }, arguments: @escaping () -> [String]
    ) {
      self.context = context
      self.logger = logger
      self.interval = interval
      self.timeout = timeout
      self.enabled = enabled
      self.arguments = arguments
    }

    /// Runs the command every `interval` seconds, and now when `immediately`.
    func start(immediately: Bool = true) {
      timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
        self?.run()
      }
      if immediately {
        run()
      }
    }

    /// Runs the command every `interval` seconds from now on, when it changed and it is running on a schedule.
    func reschedule(_ interval: TimeInterval) {
      guard interval != self.interval, timer != nil else {
        return
      }
      self.interval = interval
      timer?.invalidate()
      start(immediately: false)
      context.log("Runs every \(Int(interval)) seconds now", level: "info", logger: logger)
    }

    /// Runs the command, unless disabled or the previous run is still going.
    func run() {
      guard enabled() else {
        return
      }
      guard !running else {
        context.log("Previous sync still running, skipping", level: "warning", logger: logger)
        return
      }
      running = true
      let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
      ScheduleProcess.run(executable: executable, arguments: arguments(), timeout: timeout) {
        [weak self] result in
        guard let self else {
          return
        }
        self.running = false
        let (links, rest) = ScheduleOutput.links(in: result.output)
        let output = ScheduleOutput.trimmed(rest)
        self.context.clipboard.recordBelowLatestIfMissing(links)
        if result.status != 0 {
          let reason = result.timedOut ? "timed out after \(Int(self.timeout)) seconds, " : ""
          self.context.log("Sync failed (\(reason)\(result.status)): \(output)", level: "error", logger: self.logger)
          return
        }
        self.context.log(output, logger: self.logger)
      }
    }
  }
}
