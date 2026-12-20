import Foundation
import NailgunCore

/// Events sent to the program that started the daemon, one JSON object per line on stdout, and the log of nailgun.
enum Output {
  private static let lock = NSLock()

  /// Writes `event` with its `fields` as a JSON line.
  static func send(_ event: String, _ fields: [String: Any] = [:]) {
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
  static func log(_ message: String, level: String = "info", logger: String = "nailgun") {
    Log.write(message, level: level, logger: logger)
  }

  /// Shows `message` in an alert.
  static func alert(_ message: String) {
    DispatchQueue.main.async {
      Alert.show(message)
    }
  }
}

/// The SQLite log of nailgun (`LogDatabase`), shown by the log viewer and `nailgun daemon logs`. Its first use imports the
/// JSON Lines log it replaced.
enum Log {
  /// Kept with the rest of nailgun's data, in a database of its own so its writes never wait on the store's.
  static let path = Paths.expand("~/.local/share/nailgun/logs.sqlite")
  /// Where the log was before, moved to `path` by `prepare`.
  static let formerPath = Paths.expand("~/Library/Logs/nailgun/logs.sqlite")
  /// The JSON Lines log of nailgun before the SQLite one, imported then renamed with a `.migrated` suffix.
  static let legacyPath = Paths.expand("~/Library/Logs/nailgun/logs.jsonl")

  /// Moves the log from where it was before, else imports the JSON Lines log when it is new, so whoever opens it
  /// first, the daemon or `nailgun daemon logs`, never starts an empty one beside the old one.
  static func prepare() throws {
    if try !LogDatabase.move(from: formerPath, to: path) {
      try LogDatabase.migrate(legacyPath: legacyPath, to: path)
    }
  }

  private static let queue = DispatchQueue(label: "nailgun.log")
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
  static func append(_ line: String) {
    queue.async {
      do {
        try open().append(line)
      } catch {
        FileHandle.standardError.write(Data("[log] error: could not write \(path): \(error)\n".utf8))
      }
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
