import AppKit
import NailgunCore

/// Logs the Herdr agents turning blocked (needs you) or done to `~/.local/share/nailgun/herdr-notifications.jsonl`,
/// following `hc events`, since Herdr keeps no history of its notifications, and lists them with the
/// `herdr.notifications` action, Enter focusing the agent. Also shows a big overlay when an agent needs the user once
/// the computer is left alone for `herdrWaitingAlertSeconds` (`HerdrWaitingOverlay`).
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
      client: client, threshold: context.settings.value("herdrWaitingAlertSeconds", as: Double.self) ?? 60)
    overlay.start()
    waitingOverlay = overlay
    guard let hc = Shell.which("hc") else {
      context.log("hc not found, Herdr notifications are not logged", level: "warning", logger: Self.name)
      return
    }
    let thread = Thread { [weak self] in self?.follow(hc) }
    thread.name = "nailgun.herdr.notifications"
    thread.start()
  }

  /// Runs `hc events --json` and logs its notifications, starting it again whenever it ends. Blocks its thread.
  private func follow(_ hc: String) {
    Self.trim()
    while true {
      var notifications = HerdrNotifications()
      let process = Process()
      process.executableURL = URL(fileURLWithPath: hc)
      process.arguments = ["events", "--json"]
      let output = Pipe()
      process.standardOutput = output
      process.standardError = FileHandle.nullDevice
      process.standardInput = FileHandle.nullDevice
      do {
        try process.run()
        var buffer = Data()
        while true {
          let chunk = output.fileHandleForReading.availableData
          if chunk.isEmpty {
            break
          }
          buffer.append(chunk)
          while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...newline)
            notifications.notifications(line: line).forEach(append)
          }
        }
        process.waitUntilExit()
      } catch {
        context.log("Could not run hc events: \(error)", level: "error", logger: Self.name)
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
            let folder = (notification.folder as NSString).abbreviatingWithTildeInPath
            guard FuzzyMatcher.matches(text + " " + folder, query: query) else {
              return nil
            }
            let when = formatter.localizedString(for: notification.date, relativeTo: Date())
            return PickerRow(
              text: text, subText: [when, folder].filter { !$0.isEmpty }.joined(separator: " · "), id: index)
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
