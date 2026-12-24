import Foundation
import NailgunCore
import NailgunKit

/// `nailgun utils activity-hours`: prints the unlocked time of each recent day from the activity events of the logs.
enum ActivityHoursCommand {
  /// The options of `nailgun utils activity-hours`, shown by its `--help`.
  static let options = """
      --days  Number of days to show, including today, 7 by default
      --file  Comma separated logs, SQLite (.sqlite) or JSON Lines, missing ones skipped; nailgun's logs and the old
              Hammerspoon one by default
    """

  /// Default logs: nailgun's SQLite one (where it was before too), its JSON Lines one before it, and Hammerspoon's for the events recorded
  /// before nailgun replaced it.
  static var defaultFiles: [String] {
    let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")
    return [
      Log.path,
      Log.formerPath,
      Log.legacyPath,
      logs.appendingPathComponent("hammerspoon/logs.jsonl").path,
    ]
  }

  /// Runs the command with its `arguments`, those after `activity-hours`.
  static func run(_ arguments: [String]) {
    var arguments = arguments
    let files = takeOption("file", from: &arguments).map { $0.split(separator: ",").map(String.init) } ?? defaultFiles
    let days = takeOption("days", from: &arguments).map { Int($0) ?? 0 } ?? 7
    guard arguments.isEmpty, days > 0 else {
      fail(NailgunCLI.usage(["utils", "activity-hours"]))
    }
    var events: [ActivityHours.Event] = []
    for path in files where FileManager.default.fileExists(atPath: path) {
      do {
        events += try ActivityHours.parse(read(path))
      } catch {
        fail("Failed to read \(path): \(error)")
      }
    }
    events = events.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "EEE yyyy-MM-dd"
    var total: TimeInterval = 0
    for day in ActivityHours.sumUnlocked(events, now: Date(), days: days) {
      print("\(formatter.string(from: day.day))  \(ActivityHours.format(day.seconds))")
      total += day.seconds
    }
    print("Total".padding(toLength: 14, withPad: " ", startingAt: 0) + "  " + ActivityHours.format(total))
  }

  /// Returns the JSON lines of the log at `path`: a `LogDatabase` when it ends with `.sqlite`, else a JSON Lines file.
  private static func read(_ path: String) throws -> String {
    guard path.hasSuffix(".sqlite") else {
      return try String(contentsOfFile: path, encoding: .utf8)
    }
    return try LogDatabase(path: path).rows(after: 0).map(\.line).joined(separator: "\n")
  }
}
