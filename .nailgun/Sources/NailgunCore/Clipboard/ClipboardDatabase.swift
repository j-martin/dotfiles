import Foundation
import SQLite3

/// The SQLite file holding the clipboard history, one row per entry, latest first: its text, date and app to query it
/// with `sqlite3`, and the whole entry as JSON. Images and HTML stay in files next to it.
public enum ClipboardDatabase {
  /// Raised when SQLite fails, with its message.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  private static let schema = """
    CREATE TABLE IF NOT EXISTS clips (
      position INTEGER PRIMARY KEY,
      text TEXT NOT NULL,
      date REAL NOT NULL,
      app TEXT,
      entry TEXT NOT NULL
    )
    """

  /// Returns the path of the database for the configured `path`: itself, or with a `.sqlite` extension in place of the
  /// `.yaml` one of the previous history file.
  public static func path(for path: String) -> String {
    return path.hasSuffix(".yaml") ? String(path.dropLast(".yaml".count)) + ".sqlite" : path
  }

  /// Returns the history file the database replaces: its path with a `.yaml` extension.
  public static func legacyPath(for path: String) -> String {
    return ((path as NSString).deletingPathExtension) + ".yaml"
  }

  /// Returns the entries saved at `path`, latest first, nil when the file is missing.
  public static func read(path: String) throws -> [ClipboardEntry]? {
    guard FileManager.default.fileExists(atPath: path) else {
      return nil
    }
    let db = try open(path)
    defer { sqlite3_close(db) }
    let statement = try prepare(db, "SELECT entry FROM clips ORDER BY position")
    defer { sqlite3_finalize(statement) }
    let decoder = JSONDecoder()
    var entries: [ClipboardEntry] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      guard let text = sqlite3_column_text(statement, 0) else {
        continue
      }
      if let entry = try? decoder.decode(ClipboardEntry.self, from: Data(String(cString: text).utf8)) {
        entries.append(entry)
      }
    }
    return entries
  }

  /// Replaces the entries saved at `path` in one transaction, the file only readable by the user since it may hold
  /// private texts.
  public static func write(_ entries: [ClipboardEntry], path: String) throws {
    let directory = (path as NSString).deletingLastPathComponent
    try FileManager.default.createDirectory(
      atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let db = try open(path)
    defer { sqlite3_close(db) }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    try execute(db, "BEGIN IMMEDIATE")
    do {
      try execute(db, "DELETE FROM clips")
      let statement = try prepare(db, "INSERT INTO clips (position, text, date, app, entry) VALUES (?, ?, ?, ?, ?)")
      defer { sqlite3_finalize(statement) }
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      for (position, entry) in entries.enumerated() {
        let json = String(decoding: try encoder.encode(entry), as: UTF8.self)
        sqlite3_reset(statement)
        sqlite3_bind_int64(statement, 1, Int64(position))
        sqlite3_bind_text(statement, 2, entry.text, -1, transient)
        sqlite3_bind_double(statement, 3, entry.date.timeIntervalSince1970)
        if let app = entry.app {
          sqlite3_bind_text(statement, 4, app, -1, transient)
        } else {
          sqlite3_bind_null(statement, 4)
        }
        sqlite3_bind_text(statement, 5, json, -1, transient)
        guard sqlite3_step(statement) == SQLITE_DONE else {
          throw failure(db)
        }
      }
      try execute(db, "COMMIT")
    } catch {
      try? execute(db, "ROLLBACK")
      throw error
    }
  }

  /// Copies the entries of the YAML history file at `legacyPath` into the database at `path` when it does not exist
  /// yet, then renames the file with a `.migrated` suffix. Returns whether it migrated.
  @discardableResult
  public static func migrate(legacyPath: String, to path: String) throws -> Bool {
    let manager = FileManager.default
    guard !manager.fileExists(atPath: path), manager.fileExists(atPath: legacyPath) else {
      return false
    }
    let entries = ClipboardHistory.readYAML(path: legacyPath) ?? []
    try write(entries, path: path)
    try manager.moveItem(atPath: legacyPath, toPath: legacyPath + ".migrated")
    return true
  }

  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  private static func open(_ path: String) throws -> OpaquePointer? {
    var db: OpaquePointer?
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
      let error = failure(db)
      sqlite3_close(db)
      throw error
    }
    sqlite3_busy_timeout(db, 2000)
    try execute(db, schema)
    return db
  }

  private static func prepare(_ db: OpaquePointer?, _ sql: String) throws -> OpaquePointer? {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
      throw failure(db)
    }
    return statement
  }

  private static func execute(_ db: OpaquePointer?, _ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
      throw failure(db)
    }
  }

  private static func failure(_ db: OpaquePointer?) -> Failure {
    return Failure(description: db.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the database")
  }
}
