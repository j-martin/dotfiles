import Foundation
import Testing

@testable import NailgunCore

@Suite struct LogDatabaseTests {
  private let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("nailgun-log-database-\(UUID().uuidString)").path

  private var path: String { directory + "/logs.sqlite" }

  private func line(_ message: String) -> String {
    #"{"level":"info","logger":"test","message":"\#(message)","timestamp":"2026-12-05T12:00:00-07:00"}"#
  }

  @Test func returnsTheEntriesWrittenAfterARow() throws {
    let db = try LogDatabase(path: path)
    try db.append(line("one"))
    try db.append(line("two"))
    let first = try #require(try db.rows(after: 0).first)
    #expect(try db.rows(after: first.id).map(\.line) == [line("two")])
  }

  @Test func returnsTheLastEntriesOldestFirst() throws {
    let db = try LogDatabase(path: path)
    try db.append([line("one"), line("two"), line("three")])
    #expect(try db.tail(2).map(\.line) == [line("two"), line("three")])
  }

  @Test func skipsLinesThatAreNotJSONObjects() throws {
    let db = try LogDatabase(path: path)
    try db.append(["not json", line("one")])
    #expect(try db.tail(10).map(\.line) == [line("one")])
  }

  @Test func storesTheColumnsToQueryThem() throws {
    let db = try LogDatabase(path: path)
    try db.append(line("one"))
    let reader = try LogDatabase(path: path)
    #expect(try reader.tail(1).first.flatMap { LogEntry.parse($0.line) }?.message == "one")
  }

  @Test func migratesTheJSONLinesLogOnce() throws {
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let legacy = directory + "/logs.jsonl"
    try (line("one") + "\n" + line("two") + "\n").write(toFile: legacy, atomically: true, encoding: .utf8)
    #expect(try LogDatabase.migrate(legacyPath: legacy, to: path))
    #expect(try LogDatabase(path: path).tail(10).map(\.line) == [line("one"), line("two")])
    #expect(FileManager.default.fileExists(atPath: legacy + ".migrated"))
    #expect(try !LogDatabase.migrate(legacyPath: legacy, to: path))
  }

  @Test func movesTheDatabaseWithItsEntriesOnce() throws {
    let former = directory + "/old/logs.sqlite"
    try LogDatabase(path: former).append(line("kept"))
    #expect(try LogDatabase.move(from: former, to: path))
    #expect(try LogDatabase(path: path).tail(10).map(\.line) == [line("kept")])
    #expect(!FileManager.default.fileExists(atPath: former))
    #expect(try !LogDatabase.move(from: former, to: path))
  }

  @Test func prunesTheEntriesBeforeTheCutoffKeepingSomeLoggersLonger() throws {
    let db = try LogDatabase(path: path)
    let entry = { (logger: String, message: String, timestamp: String) in
      #"{"level":"info","logger":"\#(logger)","message":"\#(message)","timestamp":"\#(timestamp)"}"#
    }
    try db.append([
      entry("test", "old", "2026-12-05T12:00:00-07:00"),
      entry("test", "new", "2026-12-06T12:00:00-07:00"),
      entry("activity", "kept", "2026-12-04T12:00:00-07:00"),
      entry("activity", "too old", "2026-11-01T12:00:00-07:00"),
    ])
    let formatter = ISO8601DateFormatter()
    let cutoff = try #require(formatter.date(from: "2026-12-06T00:00:00Z"))
    let activityCutoff = try #require(formatter.date(from: "2026-12-01T00:00:00Z"))
    #expect(try db.prune(before: cutoff, kept: ["activity": activityCutoff]) == 2)
    #expect(try db.tail(10).compactMap { LogEntry.parse($0.line)?.message } == ["new", "kept"])
  }
}
