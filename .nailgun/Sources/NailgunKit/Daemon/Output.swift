import Foundation
import NailgunCore

/// Events sent to the program that started the daemon, one JSON object per line on stdout, and the log of nailgun.
package enum Output {
  private static let lock = NSLock()

  /// Writes `event` with its `fields` as a JSON line.
  package static func send(_ event: String, _ fields: [String: Any] = [:]) {
    var object = fields
    object["event"] = event
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else {
      return
    }
    lock.lock()
    defer { lock.unlock() }
    FileHandle.standardOutput.write(data + Data("\n".utf8))
  }

  /// Appends `message` to the nailgun log, `level` being `error`, `warning`, `info` or `debug`, `logger` the module.
  package static func log(_ message: String, level: String = "info", logger: String = "nailgun") {
    Log.write(message, level: level, logger: logger)
  }

  /// Shows `message` in an alert.
  package static func alert(_ message: String) {
    DispatchQueue.main.async {
      Alert.show(message)
    }
  }
}

/// The SQLite log of nailgun (`LogDatabase`), shown by the log viewer and `nailgun daemon logs`. Its first use imports the
/// JSON Lines log it replaced.
package enum Log {
  /// Kept with the rest of nailgun's data, in a database of its own so its writes never wait on the store's.
  package static let path = Paths.expand("~/.local/share/nailgun/logs.sqlite")
  /// Where the log was before, moved to `path` by `prepare`.
  package static let formerPath = Paths.expand("~/Library/Logs/nailgun/logs.sqlite")
  /// The JSON Lines log of nailgun before the SQLite one, imported then renamed with a `.migrated` suffix.
  package static let legacyPath = Paths.expand("~/Library/Logs/nailgun/logs.jsonl")

  /// Moves the log from where it was before, else imports the JSON Lines log when it is new, so whoever opens it
  /// first, the daemon or `nailgun daemon logs`, never starts an empty one beside the old one.
  package static func prepare() throws {
    if try !LogDatabase.move(from: formerPath, to: path) {
      try LogDatabase.migrate(legacyPath: legacyPath, to: path)
    }
  }

  /// How long the entries are kept, the activity events longer for `nailgun utils activity-hours`.
  static let keptSeconds: TimeInterval = 24 * 60 * 60
  static let activityKeptSeconds: TimeInterval = 31 * 24 * 60 * 60
  /// How often the old entries are deleted.
  private static let pruneSeconds: TimeInterval = 60 * 60
  /// Deleted entries past which the file is rebuilt to shrink it.
  private static let vacuumRows = 10000

  private static let queue = DispatchQueue(label: "nailgun.log")
  /// When the old entries were last deleted, on `queue`.
  private static var prunedAt: Date?
  /// Opened on `queue` by the first entry.
  private static var database: LogDatabase?
  private static let formatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = .current
    return formatter
  }()

  /// Appends an entry, and mirrors it on stderr for `nailgun daemon` run in a terminal.
  static func write(_ message: String, level: String, logger: String) {
    let entry: [String: Any] = [
      "timestamp": formatter.string(from: Date()), "level": level, "logger": logger, "message": message,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else {
      return
    }
    append(String(decoding: data, as: UTF8.self))
    queue.async {
      FileHandle.standardError.write(Data("[\(logger)] \(level): \(message)\n".utf8))
    }
  }

  /// Appends the JSON object `line`, e.g. a structured event.
  package static func append(_ line: String) {
    queue.async {
      do {
        let database = try open()
        try database.append(line)
        try pruneIfDue(database)
      } catch {
        FileHandle.standardError.write(Data("[log] error: could not write \(path): \(error)\n".utf8))
      }
    }
  }

  /// Deletes the entries older than `keptSeconds`, and the activity events older than `activityKeptSeconds`, at
  /// most every `pruneSeconds`. Call on `queue`.
  private static func pruneIfDue(_ database: LogDatabase) throws {
    let now = Date()
    if let prunedAt, now.timeIntervalSince(prunedAt) < pruneSeconds {
      return
    }
    prunedAt = now
    let deleted = try database.prune(
      before: now.addingTimeInterval(-keptSeconds),
      kept: [ActivityHours.logger: now.addingTimeInterval(-activityKeptSeconds)])
    if deleted >= vacuumRows {
      try database.vacuum()
    }
  }

  /// Returns the database, opened once, after importing the JSON Lines log when it is new. Call on `queue`.
  private static func open() throws -> LogDatabase {
    if let database {
      return database
    }
    try prepare()
    let opened = try LogDatabase(path: path)
    database = opened
    return opened
  }
}
