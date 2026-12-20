import Foundation
import SQLite3

/// The SQLite database of the dictations: one row per dictation, its text and its clip, encoded (FLAC) as a blob, empty
/// when the clip was not kept: only the training data and the latest dictations keep theirs (see `dropClips`). WAL mode,
/// so the daemon writes while `nailgun dictation fine-tune` reads.
public final class DictationDatabase {
  /// Raised when SQLite fails, with its message.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  private static let schema = """
    CREATE TABLE IF NOT EXISTS dictations (
      id TEXT PRIMARY KEY,
      created_at TEXT NOT NULL,
      duration REAL NOT NULL,
      raw_text TEXT NOT NULL,
      pasted_text TEXT NOT NULL,
      corrected_text TEXT,
      app TEXT,
      audio_format TEXT NOT NULL,
      audio BLOB NOT NULL
    );
    CREATE INDEX IF NOT EXISTS dictations_created_at ON dictations (created_at);
    CREATE TABLE IF NOT EXISTS fine_tune_runs (
      started_at TEXT NOT NULL,
      kind TEXT NOT NULL,
      seconds REAL NOT NULL
    )
    """

  private static let columns = "id, created_at, duration, raw_text, pasted_text, corrected_text, app, audio_format"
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
    sqlite3_busy_timeout(db, 5000)
    try execute("PRAGMA journal_mode = WAL")
    try execute(Self.schema)
  }

  deinit {
    sqlite3_close(db)
  }

  /// Saves `record` with its clip, `audio` encoded as its `audioFormat`, nil not to keep it, replacing a dictation of
  /// the same id.
  public func insert(_ record: DictationRecord, audio: Data?) throws {
    let statement = try prepare(
      "INSERT OR REPLACE INTO dictations (\(Self.columns), audio) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, record.id)
    bind(statement, 2, record.createdAt)
    sqlite3_bind_double(statement, 3, record.duration)
    bind(statement, 4, record.rawText)
    bind(statement, 5, record.pastedText)
    bind(statement, 6, record.correctedText)
    bind(statement, 7, record.app)
    bind(statement, 8, record.audioFormat)
    if let audio, !audio.isEmpty {
      _ = audio.withUnsafeBytes { bytes in
        sqlite3_bind_blob(statement, 9, bytes.baseAddress, Int32(bytes.count), Self.transient)
      }
    } else {
      sqlite3_bind_zeroblob(statement, 9, 0)
    }
    try step(statement)
  }

  /// Drops the clips of the dictations without what was said, except those of the `keeping` latest dictations, which
  /// can still be replayed and corrected (at least the latest); returns how many were dropped.
  @discardableResult
  public func dropClips(keeping latest: Int) throws -> Int {
    let statement = try prepare(
      """
      UPDATE dictations SET audio = zeroblob(0)
      WHERE corrected_text IS NULL AND length(audio) > 0
        AND id NOT IN (SELECT id FROM dictations ORDER BY created_at DESC, rowid DESC LIMIT ?)
      """)
    defer { sqlite3_finalize(statement) }
    sqlite3_bind_int64(statement, 1, Int64(max(latest, 1)))
    try step(statement)
    return Int(sqlite3_changes(db))
  }

  /// Returns the encoded clip of the dictation of `id`, nil when it was not kept.
  public func audio(id: String) throws -> Data? {
    let statement = try prepare("SELECT audio FROM dictations WHERE id = ? AND length(audio) > 0")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, id)
    guard sqlite3_step(statement) == SQLITE_ROW else {
      return nil
    }
    let count = Int(sqlite3_column_bytes(statement, 0))
    return sqlite3_column_blob(statement, 0).map { Data(bytes: $0, count: count) }
  }

  /// Returns whether a dictation of `id` is saved.
  public func contains(id: String) throws -> Bool {
    let statement = try prepare("SELECT 1 FROM dictations WHERE id = ?")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, id)
    return sqlite3_step(statement) == SQLITE_ROW
  }

  /// Returns the latest dictation with its clip, the only ones it can be corrected, nil when there is none.
  public func last() throws -> DictationRecord? {
    let statement = try prepare(
      "SELECT \(Self.columns) FROM dictations WHERE length(audio) > 0 ORDER BY created_at DESC, rowid DESC LIMIT 1")
    defer { sqlite3_finalize(statement) }
    return sqlite3_step(statement) == SQLITE_ROW ? record(statement) : nil
  }

  /// Returns every dictation, oldest first, without their clips.
  public func records() throws -> [DictationRecord] {
    let statement = try prepare("SELECT \(Self.columns) FROM dictations ORDER BY created_at, rowid")
    defer { sqlite3_finalize(statement) }
    var records: [DictationRecord] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      records.append(record(statement))
    }
    return records
  }

  /// A dictation with the bytes of its encoded clip, 0 when not kept.
  public struct Listed: Equatable, Sendable {
    public var record: DictationRecord
    public var audioBytes: Int

    /// Whether its clip was kept, so it can be corrected and trained on.
    public var hasAudio: Bool { audioBytes > 0 }
    /// Whether `nailgun dictation fine-tune` trains on it: what was said is saved with its clip.
    public var isTraining: Bool { hasAudio && record.correctedText != nil }

    public init(record: DictationRecord, audioBytes: Int) {
      self.record = record
      self.audioBytes = audioBytes
    }
  }

  /// Returns every dictation with the size of its clip, oldest first.
  public func listed() throws -> [Listed] {
    let statement = try prepare("SELECT \(Self.columns), length(audio) FROM dictations ORDER BY created_at, rowid")
    defer { sqlite3_finalize(statement) }
    var rows: [Listed] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      rows.append(Listed(record: record(statement), audioBytes: Int(sqlite3_column_int64(statement, 8))))
    }
    return rows
  }

  /// Returns the bytes the database at `path` takes on disk, its WAL and shared memory files included.
  public static func fileBytes(path: String) -> Int64 {
    return ["", "-wal", "-shm"].reduce(0) { total, suffix in
      let size = (try? FileManager.default.attributesOfItem(atPath: path + suffix))?[.size] as? NSNumber
      return total + (size?.int64Value ?? 0)
    }
  }

  /// Saves `text`, trimmed, as what was said in the dictation of `id`; returns the number of corrected dictations,
  /// nil when there is no such dictation with its clip or the text is empty.
  @discardableResult
  public func correct(id: String, text: String) throws -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return nil
    }
    let statement = try prepare("UPDATE dictations SET corrected_text = ? WHERE id = ? AND length(audio) > 0")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, trimmed)
    bind(statement, 2, id)
    try step(statement)
    guard sqlite3_changes(db) > 0 else {
      return nil
    }
    return try correctedCount()
  }

  /// Returns the number of corrected dictations with their clips, the ones `nailgun dictation fine-tune` trains on.
  public func correctedCount() throws -> Int {
    let statement = try prepare(
      "SELECT COUNT(*) FROM dictations WHERE corrected_text IS NOT NULL AND length(audio) > 0")
    defer { sqlite3_finalize(statement) }
    return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
  }

  /// Writes the clip of each corrected dictation to `directory` as `<id>.<format>` and returns their training
  /// entries, oldest first.
  public func exportCorrected(to directory: String) throws -> [DictationEntry] {
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let statement = try prepare(
      """
      SELECT id, duration, corrected_text, audio_format, audio FROM dictations
      WHERE corrected_text IS NOT NULL AND length(audio) > 0 ORDER BY created_at, rowid
      """)
    defer { sqlite3_finalize(statement) }
    var entries: [DictationEntry] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      let path = (directory as NSString).appendingPathComponent(
        text(statement, 0) + "." + text(statement, 3))
      let count = Int(sqlite3_column_bytes(statement, 4))
      let audio = sqlite3_column_blob(statement, 4).map { Data(bytes: $0, count: count) } ?? Data()
      try audio.write(to: URL(fileURLWithPath: path))
      entries.append(
        DictationEntry(audioFilepath: path, duration: sqlite3_column_double(statement, 1), text: text(statement, 2)))
    }
    return entries
  }

  /// What `importDictations` did: the dictations added, those completed (what was said, or the clip, taken from the
  /// other database where this one has none), and those left as they were.
  public struct ImportCounts: Equatable, Sendable {
    public var added: Int
    public var completed: Int
    public var unchanged: Int

    public init(added: Int, completed: Int, unchanged: Int) {
      self.added = added
      self.completed = completed
      self.unchanged = unchanged
    }
  }

  /// Merges the dictations of the database at `path`, e.g. another machine's, into this one: those it lacks added,
  /// those it has given what was said and the clip when it has none of them, a correction made here never replaced.
  public func importDictations(from path: String) throws -> ImportCounts {
    guard FileManager.default.fileExists(atPath: path) else {
      throw Failure(description: "no database at \(path)")
    }
    let attach = try prepare("ATTACH DATABASE ? AS imported")
    bind(attach, 1, path)
    defer { try? execute("DETACH DATABASE imported") }
    do {
      try step(attach)
      sqlite3_finalize(attach)
    } catch {
      sqlite3_finalize(attach)
      throw Failure(description: "could not open \(path): \(error)")
    }
    guard try count("SELECT COUNT(*) FROM imported.sqlite_master WHERE type = 'table' AND name = 'dictations'") > 0
    else {
      throw Failure(description: "\(path) is not a dictation database: it has no dictations table")
    }
    let total = try count("SELECT COUNT(*) FROM imported.dictations")
    try execute("BEGIN IMMEDIATE")
    do {
      try execute(
        """
        INSERT INTO main.dictations (\(Self.columns), audio)
        SELECT \(Self.columns), audio FROM imported.dictations
        WHERE id NOT IN (SELECT id FROM main.dictations)
        """)
      let added = Int(sqlite3_changes(db))
      try execute(
        """
        UPDATE main.dictations SET
          corrected_text = COALESCE(main.dictations.corrected_text, other.corrected_text),
          audio = CASE WHEN length(main.dictations.audio) > 0 THEN main.dictations.audio ELSE other.audio END,
          audio_format = CASE
            WHEN length(main.dictations.audio) > 0 THEN main.dictations.audio_format ELSE other.audio_format END
        FROM imported.dictations AS other
        WHERE other.id = main.dictations.id AND (
          (main.dictations.corrected_text IS NULL AND other.corrected_text IS NOT NULL)
          OR (length(main.dictations.audio) = 0 AND length(other.audio) > 0))
        """)
      let completed = Int(sqlite3_changes(db))
      try execute("COMMIT")
      return ImportCounts(added: added, completed: completed, unchanged: total - added - completed)
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  /// Records that a fine-tuning run of `kind` (e.g. `train`, `eval`) started at `startedAt` succeeded in `seconds`.
  public func recordFineTuneRun(kind: String, startedAt: Date, seconds: Double) throws {
    let statement = try prepare("INSERT INTO fine_tune_runs (started_at, kind, seconds) VALUES (?, ?, ?)")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, ISO8601DateFormatter().string(from: startedAt))
    bind(statement, 2, kind)
    sqlite3_bind_double(statement, 3, seconds)
    try step(statement)
  }

  /// Returns how long the `last` fine-tuning runs of `kind` took, in seconds, the latest first.
  public func fineTuneRunSeconds(kind: String, last: Int = 10) throws -> [Double] {
    let statement = try prepare(
      "SELECT seconds FROM fine_tune_runs WHERE kind = ? ORDER BY started_at DESC, rowid DESC LIMIT ?")
    defer { sqlite3_finalize(statement) }
    bind(statement, 1, kind)
    sqlite3_bind_int64(statement, 2, Int64(max(last, 1)))
    var seconds: [Double] = []
    while sqlite3_step(statement) == SQLITE_ROW {
      seconds.append(sqlite3_column_double(statement, 0))
    }
    return seconds
  }

  private func count(_ sql: String) throws -> Int {
    let statement = try prepare(sql)
    defer { sqlite3_finalize(statement) }
    guard sqlite3_step(statement) == SQLITE_ROW else {
      throw Self.failure(db)
    }
    return Int(sqlite3_column_int64(statement, 0))
  }

  private func record(_ statement: OpaquePointer?) -> DictationRecord {
    return DictationRecord(
      id: text(statement, 0), createdAt: text(statement, 1), duration: sqlite3_column_double(statement, 2),
      rawText: text(statement, 3), pastedText: text(statement, 4), correctedText: optionalText(statement, 5),
      app: optionalText(statement, 6), audioFormat: text(statement, 7))
  }

  private func text(_ statement: OpaquePointer?, _ column: Int32) -> String {
    return optionalText(statement, column) ?? ""
  }

  private func optionalText(_ statement: OpaquePointer?, _ column: Int32) -> String? {
    return sqlite3_column_text(statement, column).map { String(cString: $0) }
  }

  private func bind(_ statement: OpaquePointer?, _ index: Int32, _ value: String?) {
    if let value {
      sqlite3_bind_text(statement, index, value, -1, Self.transient)
    } else {
      sqlite3_bind_null(statement, index)
    }
  }

  private func step(_ statement: OpaquePointer?) throws {
    guard sqlite3_step(statement) == SQLITE_DONE else {
      throw Self.failure(db)
    }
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
