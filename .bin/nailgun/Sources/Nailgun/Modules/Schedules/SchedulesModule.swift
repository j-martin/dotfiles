import Foundation
import NailgunCore

/// Runs `nailgun` subcommands periodically:
///
/// - `nailgun sync github-reviews` and `nailgun sync jira`, every 5 minutes, logged as `githubReviews` and
///   `jiraTickets`. The first one gets `RIC_IGNORED_REPOSITORIES` from the login shell.
/// - `nailgun snippets generate`, every 12 hours, logged as `snippetsGenerator`, and at start when the output
///   directory has no YAML files.
///
/// Settings: `remindersList` (see `Settings.remindersList`), `remindersSyncInterval` (seconds, default 300) and
/// `snippetsGenerateInterval` (seconds, default 43200), both read at start.
final class SchedulesModule: Module {
  static let name = "schedules"

  private static let defaultSyncInterval: TimeInterval = 5 * 60
  private static let syncTimeout: TimeInterval = 2 * 60
  private static let defaultGenerateInterval: TimeInterval = 12 * 60 * 60
  private static let generateTimeout: TimeInterval = 10 * 60
  private static let shellTimeout: TimeInterval = 30
  private static let snippetsDirectory = Paths.expand("~/.local/share/nailgun/snippets")

  private let context: ModuleContext
  private var commands: [ScheduledCommand] = []

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    let syncInterval = context.settings.value("remindersSyncInterval", as: Double.self) ?? Self.defaultSyncInterval
    let settings = context.settings

    let github = scheduled(
      logger: "githubReviews", interval: syncInterval, timeout: Self.syncTimeout,
      arguments: { ScheduleOutput.syncArguments("github-reviews", list: settings.remindersList) })
    let jira = scheduled(
      logger: "jiraTickets", interval: syncInterval, timeout: Self.syncTimeout,
      arguments: { ScheduleOutput.syncArguments("jira", list: settings.remindersList) })
    readIgnoredRepositories {
      github.environment["RIC_IGNORED_REPOSITORIES"] = $0
    } then: {
      github.start()
    }
    jira.start()

    let generateInterval =
      context.settings.value("snippetsGenerateInterval", as: Double.self) ?? Self.defaultGenerateInterval
    let generator = scheduled(
      logger: "snippetsGenerator", interval: generateInterval, timeout: Self.generateTimeout,
      arguments: { ["snippets", "generate", "-output-dir", Self.snippetsDirectory] })
    generator.start(immediately: Self.isMissingSnippets)
  }

  private func scheduled(
    logger: String, interval: TimeInterval, timeout: TimeInterval, arguments: @escaping () -> [String]
  ) -> ScheduledCommand {
    let command = ScheduledCommand(
      context: context, logger: logger, interval: interval, timeout: timeout, arguments: arguments)
    commands.append(command)
    return command
  }

  /// Whether the generated snippets directory has no YAML files yet.
  private static var isMissingSnippets: Bool {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: snippetsDirectory)) ?? []
    return !ScheduleOutput.hasSnippetFiles(names)
  }

  /// Reads `RIC_IGNORED_REPOSITORIES` from the login shell, which has the user's environment unlike the daemon, calls
  /// `set` with it when set, then `then`.
  private func readIgnoredRepositories(set: @escaping (String?) -> Void, then: @escaping () -> Void) {
    ScheduleProcess.run(
      executable: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
      arguments: ScheduleOutput.ignoredRepositoriesShellArguments, timeout: Self.shellTimeout
    ) { [context] result in
      let ignored = ScheduleOutput.ignoredRepositories(fromShellOutput: result.output)
      if ignored.isEmpty {
        set(nil)
        context.log(
          "RIC_IGNORED_REPOSITORIES is not set in the shell (exit \(result.status)), no repository is ignored",
          logger: "githubReviews")
      } else {
        set(ignored)
      }
      then()
    }
  }
}

extension SchedulesModule {
  /// A `nailgun` subcommand run on a timer, never twice at once, its output logged.
  fileprivate final class ScheduledCommand {
    var environment: [String: String] = [:]

    private let context: ModuleContext
    private let logger: String
    private let interval: TimeInterval
    private let timeout: TimeInterval
    private let arguments: () -> [String]
    private var timer: Timer?
    private var running = false

    init(
      context: ModuleContext, logger: String, interval: TimeInterval, timeout: TimeInterval,
      arguments: @escaping () -> [String]
    ) {
      self.context = context
      self.logger = logger
      self.interval = interval
      self.timeout = timeout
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

    /// Runs the command, unless the previous run is still going.
    func run() {
      guard !running else {
        context.log("Previous sync still running, skipping", level: "warning", logger: logger)
        return
      }
      running = true
      let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
      ScheduleProcess.run(executable: executable, arguments: arguments(), environment: environment, timeout: timeout) {
        [weak self] result in
        guard let self else {
          return
        }
        self.running = false
        let output = ScheduleOutput.trimmed(result.output)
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
