import Foundation

/// nailgun's generated data, in one SQLite database (`~/.local/share/nailgun/nailgun.sqlite`): each cache or state a
/// JSON document of the `documents` table, by name, and the logs in tables of their own (see `HerdrNotificationLog`).
/// The JSON file a document was kept in before is imported the first time the store at the default path reads it, then
/// renamed `.migrated`.
public final class NailgunStore {
  /// The database of the user's data.
  public static let defaultPath = Paths.expand("~/.local/share/nailgun/nailgun.sqlite")

  private static let schema = """
    CREATE TABLE IF NOT EXISTS documents (
      name TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    """

  /// The database, for the tables of its logs.
  public let connection: SQLiteConnection
  /// Whether it is the user's store, the one importing the legacy JSON files: never a test's.
  public let importsLegacy: Bool

  /// Opens the store at `path`, creating it when missing.
  public init(path: String = NailgunStore.defaultPath) throws {
    connection = try SQLiteConnection(path: path)
    importsLegacy = path == Self.defaultPath
    try connection.script(Self.schema)
  }

  /// Returns the JSON document `name`, imported from the `legacy` file when the store lacks it, nil when neither has
  /// it.
  public func document(_ name: String, legacy: String? = nil) throws -> Data? {
    let rows = try connection.query("SELECT value FROM documents WHERE name = ?", [.text(name)])
    if let value = rows.first?.first?.data {
      return value
    }
    guard importsLegacy, let legacy, let data = FileManager.default.contents(atPath: legacy) else {
      return nil
    }
    try setDocument(name, data)
    try? FileManager.default.moveItem(atPath: legacy, toPath: legacy + ".migrated")
    return data
  }

  /// Saves `data`, a JSON document, as `name`.
  public func setDocument(_ name: String, _ data: Data) throws {
    try connection.execute(
      "INSERT OR REPLACE INTO documents (name, value, updated_at) VALUES (?, ?, ?)",
      [.text(name), .text(String(decoding: data, as: UTF8.self)), .text(ISO8601DateFormatter().string(from: Date()))])
  }

  /// Returns the document `name` decoded, see `document`, nil when missing or unreadable.
  public func read<T: Decodable>(
    _ name: String, as type: T.Type, legacy: String? = nil, decoder: JSONDecoder = JSONDecoder()
  ) -> T? {
    guard let data = try? document(name, legacy: legacy) else {
      return nil
    }
    return try? decoder.decode(type, from: data)
  }

  /// Saves `value` encoded as the document `name`.
  public func write<T: Encodable>(_ name: String, _ value: T, encoder: JSONEncoder = JSONEncoder()) throws {
    try setDocument(name, try encoder.encode(value))
  }
}
