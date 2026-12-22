import Foundation

#if canImport(SQLite3)
  import SQLite3
#else
  import CSQLite
#endif

/// A SQLite database, opened in WAL mode so a process writes while others read, waiting up to 5 seconds for a lock.
public final class SQLiteConnection {
  /// Raised when SQLite fails, with its message.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// A value bound to a statement or read from a row.
  public enum Value: Equatable, Sendable {
    case text(String)
    case integer(Int64)
    case real(Double)
    case blob(Data)
    case null

    /// The text, nil for another type.
    public var text: String? {
      if case .text(let value) = self {
        return value
      }
      return nil
    }

    /// The number, integer or real, nil for another type.
    public var double: Double? {
      switch self {
      case .real(let value): return value
      case .integer(let value): return Double(value)
      default: return nil
      }
    }

    /// The bytes of a blob, or of a text, nil for another type.
    public var data: Data? {
      switch self {
      case .blob(let value): return value
      case .text(let value): return Data(value.utf8)
      default: return nil
      }
    }
  }

  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  private let db: OpaquePointer?

  /// Opens the database at `path`, creating it and its directory when missing.
  public init(path: String) throws {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    var db: OpaquePointer?
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
      let error = Self.failure(db, path)
      sqlite3_close(db)
      throw error
    }
    self.db = db
    sqlite3_busy_timeout(db, 5000)
    try script("PRAGMA journal_mode = WAL")
  }

  deinit {
    sqlite3_close(db)
  }

  /// Runs `sql`, statements separated by `;`, without values, e.g. a schema.
  public func script(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
      throw Self.failure(db, sql)
    }
  }

  /// Runs the one statement `sql` with `values` bound to its `?`, for its effect.
  public func execute(_ sql: String, _ values: [Value] = []) throws {
    _ = try query(sql, values)
  }

  /// Runs the one statement `sql` with `values` bound to its `?`, and returns its rows.
  public func query(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
      throw Self.failure(db, sql)
    }
    defer { sqlite3_finalize(statement) }
    for (offset, value) in values.enumerated() {
      bind(statement, Int32(offset + 1), value)
    }
    var rows: [[Value]] = []
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_ROW:
        rows.append((0..<sqlite3_column_count(statement)).map { column(statement, $0) })
      case SQLITE_DONE:
        return rows
      default:
        throw Self.failure(db, sql)
      }
    }
  }

  /// Runs `body` in a transaction, committed when it returns, rolled back when it throws.
  public func transaction<T>(_ body: () throws -> T) throws -> T {
    try script("BEGIN IMMEDIATE")
    do {
      let result = try body()
      try script("COMMIT")
      return result
    } catch {
      try? script("ROLLBACK")
      throw error
    }
  }

  private func bind(_ statement: OpaquePointer?, _ index: Int32, _ value: Value) {
    switch value {
    case .text(let text):
      sqlite3_bind_text(statement, index, text, -1, Self.transient)
    case .integer(let integer):
      sqlite3_bind_int64(statement, index, integer)
    case .real(let real):
      sqlite3_bind_double(statement, index, real)
    case .blob(let data):
      data.withUnsafeBytes { bytes in
        _ = sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(bytes.count), Self.transient)
      }
    case .null:
      sqlite3_bind_null(statement, index)
    }
  }

  private func column(_ statement: OpaquePointer?, _ index: Int32) -> Value {
    switch sqlite3_column_type(statement, index) {
    case SQLITE_INTEGER:
      return .integer(sqlite3_column_int64(statement, index))
    case SQLITE_FLOAT:
      return .real(sqlite3_column_double(statement, index))
    case SQLITE_TEXT:
      return sqlite3_column_text(statement, index).map { .text(String(cString: $0)) } ?? .null
    case SQLITE_BLOB:
      let count = Int(sqlite3_column_bytes(statement, index))
      guard count > 0, let bytes = sqlite3_column_blob(statement, index) else {
        return .blob(Data())
      }
      return .blob(Data(bytes: bytes, count: count))
    default:
      return .null
    }
  }

  private static func failure(_ db: OpaquePointer?, _ context: String) -> Failure {
    let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "could not open the database"
    return Failure(description: "\(message) (\(context.prefix(200)))")
  }
}
