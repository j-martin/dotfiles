import AppKit
import NailgunCore

/// Logs the Herdr agents turning blocked (needs you) or done to `~/.local/share/nailgun/herdr-notifications.jsonl`,
/// following Herdr core's events, since Herdr keeps no history of its notifications, and lists them with the
/// `herdr.notifications` action, Enter focusing the agent. Also shows when an agent needs the user: a corner toast while
/// the user works, a big overlay once the computer is left alone for `herdrWaitingAlertSeconds` (`HerdrWaitingOverlay`).
final class HerdrNotificationsModule: Module {
  static let name = "herdrNotifications"

  private static let path = Paths.expand("~/.local/share/nailgun/herdr-notifications.jsonl")
  /// Lines kept when the log is trimmed at start, once it has twice as many.
  private static let keptLines = 1000
  /// Seconds before `hc events` is started again once it ended, e.g. when herdr-core restarts.
  private static let restartDelay: TimeInterval = 10
  private static let appName = "Herdr"

  private let context: ModuleContext
  private let client: HerdrClient
  private var waitingOverlay: HerdrWaitingOverlay?

  init(context: ModuleContext) {
    self.context = context
    client = HerdrClient { message, level in context.log(message, level: level, logger: Self.name) }
  }

  func start() {
    context.automation.register("herdr.notifications") { [weak self] _ in self?.showPicker() }
    let overlay = HerdrWaitingOverlay(
      client: client, threshold: context.settings.value("herdrWaitingAlertSeconds", as: Double.self) ?? 30
    ) { [context] message in context.log(message, level: "info", logger: Self.name) }
    overlay.start()
    waitingOverlay = overlay
    context.settings.onChange { [weak overlay, context] in
      overlay?.threshold = context.settings.value("herdrWaitingAlertSeconds", as: Double.self) ?? 30
    }
    let thread = Thread { [weak self] in self?.follow() }
    thread.name = "nailgun.herdr.notifications"
    thread.start()
  }

  /// Follows Herdr core's events through its socket and logs their notifications, subscribing again whenever the
  /// connection ends, e.g. when `hc server` restarts. Blocks its thread.
  private func follow() {
    Self.trim()
    var reported = false
    while true {
      var notifications = HerdrNotifications()
      do {
        try HcSocket.subscribe { line in
          reported = false
          notifications.notifications(line: String(decoding: line, as: UTF8.self)).forEach(append)
        }
      } catch {
        if !reported {
          context.log("Could not follow the Herdr events: \(error)", level: "warning", logger: Self.name)
          reported = true
        }
      }
      Thread.sleep(forTimeInterval: Self.restartDelay)
    }
  }

  private func append(_ notification: HerdrNotification) {
    do {
      let line = try HerdrNotifications.line(notification) + "\n"
      let directory = (Self.path as NSString).deletingLastPathComponent
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      if !FileManager.default.fileExists(atPath: Self.path) {
        FileManager.default.createFile(atPath: Self.path, contents: nil)
      }
      let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: Self.path))
      defer { try? handle.close() }
      try handle.seekToEnd()
      try handle.write(contentsOf: Data(line.utf8))
    } catch {
      context.log("Could not log the Herdr notification: \(error)", level: "error", logger: Self.name)
    }
  }

  /// Keeps the last `keptLines` lines of the log once it has twice as many.
  private static func trim() {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
      return
    }
    let lines = content.split(separator: "\n")
    guard lines.count > 2 * keptLines else {
      return
    }
    try? (lines.suffix(keptLines).joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
  }

  private func showPicker() {
    let content = (try? String(contentsOfFile: Self.path, encoding: .utf8)) ?? ""
    let notifications = HerdrNotifications.parse(content)
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    Picker.shared.show(
      PickerRequest(
        placeholder: "Herdr notifications, latest first: ⏎ focuses the agent",
        rows: { query in
          notifications.enumerated().compactMap { index, notification in
            let text = notification.label + " - " + notification.title
            let directory = (notification.directory as NSString).abbreviatingWithTildeInPath
            guard FuzzyMatcher.matches(text + " " + directory, query: query) else {
              return nil
            }
            let when = formatter.localizedString(for: notification.date, relativeTo: Date())
            return PickerRow(
              text: text, subText: [when, directory].filter { !$0.isEmpty }.joined(separator: " · "), id: index)
          }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.focus(notifications[row.id].terminal)
          }
        }))
  }

  private func focus(_ terminal: String) {
    AppSwitcher.launchOrFocus(Self.appName)
    DispatchQueue.global().async { [client, context] in
      if client.doCommand("pane.focus", flags: ["--terminal", terminal]) == nil {
        DispatchQueue.main.async {
          context.log("\(terminal) is gone", level: "info", logger: Self.name)
          Alert.show("Herdr: \(terminal) is gone")
        }
      }
    }
  }
}
