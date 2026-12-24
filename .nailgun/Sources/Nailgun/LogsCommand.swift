import Foundation
import NailgunCore
import NailgunKit

/// `nailgun daemon logs`: prints the last entries of the SQLite log of nailgun as JSON lines, then follows it.
enum LogsCommand {
  /// The options of `nailgun daemon logs`, shown by its `--help`.
  static let options = """
      --lines   Number of entries to print, 50 by default
      --follow  Keep printing the new entries, checking every second
    """

  /// Runs the command with its `arguments`, those after `logs`.
  static func run(_ arguments: [String]) {
    var arguments = arguments
    let count = takeOption("lines", from: &arguments).map { Int($0) ?? -1 } ?? 50
    let follow = arguments.contains("--follow")
    arguments.removeAll { $0 == "--follow" }
    guard arguments.isEmpty, count >= 0 else {
      fail(NailgunCLI.usage(["daemon", "logs"]))
    }
    do {
      try Log.prepare()
      let database = try LogDatabase(path: Log.path)
      var lastID = try printed(database.tail(count), after: 0)
      while follow {
        Thread.sleep(forTimeInterval: 1)
        lastID = try printed(database.rows(after: lastID), after: lastID)
      }
    } catch {
      fail("Failed to read \(Log.path): \(error)")
    }
  }

  /// Prints the lines of `rows` and returns the id of the last one, `lastID` when there are none.
  private static func printed(_ rows: [LogDatabase.Row], after lastID: Int64) -> Int64 {
    for row in rows {
      print(row.line)
    }
    fflush(stdout)
    return rows.last?.id ?? lastID
  }
}
