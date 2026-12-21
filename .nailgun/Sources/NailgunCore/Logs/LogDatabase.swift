import Foundation
import SQLite3

/// The SQLite log of nailgun, one row per entry in the order written: its timestamp, level, logger and message to
/// query it with `sqlite3`, and the whole entry as a JSON object, the line of the JSON Lines log it replaces. WAL mode,
/// so the daemon, the CLI and readers share it.
public final class LogDatabase {
  /// Raised when SQLite fails, with its message.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// An entry: its row id, increasing in the order written, and its JSON line.
  public struct Row: Equatable, Sendable {
    public var id: Int64
    public var line: String
  }

  private static let schema = """
    CREATE TABLE IF NOT EXISTS logs (
      id INTEGER PRIMARY KEY,
      timestamp TEXT NOT NULL,
      level TEXT NOT NULL,
      logger TEXT NOT NULL,
      message TEXT NOT NULL,
      entry TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS logs_timestamp ON logs (timestamp);
    CREATE INDEX IF NOT EXISTS logs_logger ON logs (logger)
    """

  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  private let db: OpaquePointer?

  /// Opens the database at `path`, creating it and its directory when missing.
  public init(path: String) throws {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    var db: OpaquePointer?
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
      let error = Self.failure(db)
      sqlite3_close(db)
      throw error
    }
    self.db = db
    sqlite3_busy_timeout(db, 2000)
    try execute("PRAGMA journal_mode = WAL")
    try execute(Self.schema)
  }

  deinit {
    sqlite3_close(db)
  }

  /// Appends the JSON object `line`, skipped when it is not one.
  public func append(_ line: String) throws {
    try append([line])
  }

  /// Appends the JSON object `lines` in one transaction, skipping the lines that are not one.
  public func append(_ lines: [String]) throws {
    try execute("BEGIN IMMEDIATE")
    do {
      let statement = try prepare(
        "INSERT INTO logs (timestamp, level, logger, message, entry) VALUES (?, ?, ?, ?, ?)")
      defer { sqlite3_finalize(statement) }
      for line in lines {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
          continue
        }
        let columns = ["timestamp", "level", "logger", "message"].map { object[$0].map { "\($0)" } ?? "" }
        sqlite3_reset(statement)
        for (index, value) in (columns + [line]).enumerated() {
          sqlite3_bind_text(statement, Int32(index + 1), value, -1, Self.transient)
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
          throw Self.failure(db)
        }
      }
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  /// Deletes the entries written before `cutoff`, those of the loggers in `kept` only before their own cutoff, and
  /// returns how many it deleted. Compares the instants, so the time zone of each timestamp does not matter.
  @discardableResult
  public func prune(before cutoff: Date, kept: [String: Date] = [:]) throws -> Int {
    let formatter = ISO8601DateFormatter()
    let loggers = kept.keys.sorted()
    var deleted = 0
    let others = loggers.map { _ in "?" }.joined(separator: ", ")
    deleted += try delete(
      "DELETE FROM logs WHERE julianday(timestamp) < julianday(?) AND logger NOT IN (\(others))",
      [formatter.string(from: cutoff)] + loggers)
    for logger in loggers {
      deleted += try delete(
        "DELETE FROM logs WHERE logger = ? AND julianday(timestamp) < julianday(?)",
        [logger, formatter.string(from: kept[logger] ?? cutoff)])
    }
    return deleted
  }

  /// Rebuilds the file to give back the space of the deleted entries.
  public func vacuum() throws {
    try execute("VACUUM")
  }

  /// Returns the last `count` entries, oldest first.
  public func tail(_ count: Int) throws -> [Row] {
    return try rows(
      "SELECT id, entry FROM (SELECT id, entry FROM logs ORDER BY id DESC LIMIT ?) ORDER BY id", Int64(count))
  }

  /// Returns the entries written after the one of `id`, oldest first.
  public func rows(after id: Int64) throws -> [Row] {
    return try rows("SELECT id, entry FROM logs WHERE id > ? ORDER BY id", id)
  }

  /// Copies the lines of the JSON Lines log at `legacyPath` into the database at `path` when it does not exist yet,
  /// Moves the database at `formerPath`, with its WAL files, to `path` when nothing is there yet, e.g. once the logs
  /// moved directory; returns whether it moved it.
  @discardableResult
  public static func move(from formerPath: String, to path: String) throws -> Bool {
    let manager = FileManager.default
    guard !manager.fileExists(atPath: path), manager.fileExists(atPath: formerPath) else {
      return false
    }
    try manager.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    for suffix in ["-wal", "-shm", ""] where manager.fileExists(atPath: formerPath + suffix) {
      try manager.moveItem(atPath: formerPath + suffix, toPath: path + suffix)
    }
    return true
  }

  /// then renames the file with a `.migrated` suffix. Returns whether it migrated.
  @discardableResult
  public static func migrate(legacyPath: String, to path: String) throws -> Bool {
    let manager = FileManager.default
    guard !manager.fileExists(atPath: path), manager.fileExists(atPath: legacyPath) else {
      return false
    }
    let lines = try String(contentsOfFile: legacyPath, encoding: .utf8).split(separator: "\n").map(String.init)
    try LogDatabase(path: path).append(lines)
    try manager.moveItem(atPath: legacyPath, toPath: legacyPath + ".migrated")
    return true
  }

  private func rows(_ sql: String, _ value: Int64) throws -> [Row] {
    let statement = try prepare(sql)
    defer { sqlite3_finalize(statement) }
    sqlite3_bind_int64(statement, 1, value)
    var rows: [Row] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      guard let text = sqlite3_column_text(statement, 1) else {
        continue
      }
      rows.append(Row(id: sqlite3_column_int64(statement, 0), line: String(cString: text)))
    }
    return rows
  }

  private func delete(_ sql: String, _ values: [String]) throws -> Int {
    let statement = try prepare(sql)
    defer { sqlite3_finalize(statement) }
    for (index, value) in values.enumerated() {
      sqlite3_bind_text(statement, Int32(index + 1), value, -1, Self.transient)
    }
    guard sqlite3_step(statement) == SQLITE_DONE else {
      throw Self.failure(db)
    }
    return Int(sqlite3_changes(db))
  }

  private func prepare(_ sql: String) throws -> OpaquePointer? {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
      throw Self.failure(db)
    }
    return statement
  }

  private func execute(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
      throw Self.failure(db)
    }
  }

  private static func failure(_ db: OpaquePointer?) -> Failure {
    return Failure(description: db.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the database")
  }
}
