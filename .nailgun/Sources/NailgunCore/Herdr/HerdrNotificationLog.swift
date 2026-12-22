import Foundation
import NailgunFoundation

/// The Herdr notifications logged, in the `herdr_notifications` table of the `NailgunStore`, the JSON lines log they
/// were kept in before imported once.
public final class HerdrNotificationLog {
  /// The JSON lines log of the notifications before the store.
  static let legacyPath = Paths.expand("~/.local/share/nailgun/herdr-notifications.jsonl")

  private static let schema = """
    CREATE TABLE IF NOT EXISTS herdr_notifications (
      date REAL NOT NULL,
      status TEXT NOT NULL,
      terminal TEXT NOT NULL,
      title TEXT NOT NULL,
      directory TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS herdr_notifications_date ON herdr_notifications (date)
    """

  private let connection: SQLiteConnection

  /// Opens the log of the store at `path`, importing the legacy log into the user's store.
  public init(path: String = NailgunStore.defaultPath) throws {
    let store = try NailgunStore(path: path)
    connection = store.connection
    try connection.script(Self.schema)
    if store.importsLegacy, let content = try? String(contentsOfFile: Self.legacyPath, encoding: .utf8) {
      try connection.transaction {
        for notification in HerdrNotifications.parse(content).reversed() {
          try append(notification)
        }
      }
      try? FileManager.default.moveItem(atPath: Self.legacyPath, toPath: Self.legacyPath + ".migrated")
    }
  }

  /// Logs `notification`.
  public func append(_ notification: HerdrNotification) throws {
    try connection.execute(
      "INSERT INTO herdr_notifications (date, status, terminal, title, directory) VALUES (?, ?, ?, ?, ?)",
      [
        .real(notification.date.timeIntervalSince1970), .text(notification.status), .text(notification.terminal),
        .text(notification.title), .text(notification.directory),
      ])
  }

  /// Returns the notifications logged, the latest first.
  public func notifications() throws -> [HerdrNotification] {
    return try connection.query(
      "SELECT date, status, terminal, title, directory FROM herdr_notifications ORDER BY date DESC, rowid DESC"
    ).map { row in
      HerdrNotification(
        date: Date(timeIntervalSince1970: row[0].double ?? 0), status: row[1].text ?? "", terminal: row[2].text ?? "",
        title: row[3].text ?? "", directory: row[4].text ?? "")
    }
  }

  /// Keeps the latest `kept` notifications.
  public func trim(keeping kept: Int) throws {
    try connection.execute(
      """
      DELETE FROM herdr_notifications WHERE rowid NOT IN
        (SELECT rowid FROM herdr_notifications ORDER BY date DESC, rowid DESC LIMIT ?)
      """, [.integer(Int64(kept))])
  }
}
