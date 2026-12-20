import Foundation
import Testing

@testable import NailgunCore

@Suite struct LogEntryTests {
  @Test func parsesAMessageLine() {
    let entry = LogEntry.parse(
      #"{"message":"Loaded 3 snippets","timestamp":"2026-11-28T12:05:21-07:00","logger":"snippets","level":"warning"}"#)
    #expect(
      entry
        == LogEntry(
          timestamp: "2026-11-28T12:05:21-07:00", level: .warning, logger: "snippets", message: "Loaded 3 snippets"))
  }

  @Test func showsTheTypeAndFieldsOfAnEvent() {
    let entry = LogEntry.parse(#"{"type":"unlock","screen":"built-in","logger":"activity","level":"info"}"#)
    #expect(entry?.message == #"unlock {"screen":"built-in"}"#)
  }

  @Test func ignoresALineThatIsNotAnObject() {
    #expect(LogEntry.parse("not json") == nil)
  }

  @Test func formatsTheTimeLevelLoggerAndMessage() {
    let entry = LogEntry(timestamp: "2026-11-28T12:05:21-07:00", level: .error, logger: "jira", message: "failed")
    #expect(entry.formatted == "11-28 12:05:21 ERROR   [jira] failed")
  }
}

@Suite struct LogFilterTests {
  private let entry = LogEntry(timestamp: "", level: .info, logger: "snippets", message: "Loaded 1592 Snippets")

  @Test func hidesLessSevereLevels() {
    #expect(!LogFilter(level: .warning).matches(entry))
    #expect(LogFilter(level: .info).matches(entry))
  }

  @Test func showsOnlyTheSelectedLogger() {
    #expect(!LogFilter(logger: "jiraTickets").matches(entry))
    #expect(LogFilter(logger: "snippets").matches(entry))
  }

  @Test func needsEveryWordIgnoringCase() {
    #expect(LogFilter(query: "loaded SNIPPETS").matches(entry))
    #expect(!LogFilter(query: "loaded jira").matches(entry))
  }

  @Test func matchesFuzzily() {
    #expect(LogFilter(query: "snip ld1592").matches(entry))
  }
}

@Suite struct LineSplitterTests {
  @Test func keepsAPartialLineUntilItsEnd() {
    var splitter = LineSplitter()
    #expect(splitter.append(Data("one\ntw".utf8)) == ["one"])
    #expect(splitter.append(Data("o\nthree".utf8)) == ["two"])
    #expect(splitter.append(Data("\n".utf8)) == ["three"])
  }
}

@Suite struct DaemonStatusTests {
  @Test func iconShowsErrorsBeforePauses() {
    #expect(DaemonStatus().symbolName == "bolt")
    #expect(DaemonStatus(clipboardPaused: true).symbolName == "pause.circle")
    #expect(DaemonStatus(errors: ["x"], expansionPaused: true).symbolName == "exclamationmark.triangle")
  }

  @Test func summaryHasTheCountErrorsAndReloadTime() {
    let status = DaemonStatus(snippetCount: 1592, errors: ["a", "b"], reloadedAt: Date(timeIntervalSince1970: 3600))
    #expect(status.summary(timeZone: TimeZone(identifier: "UTC")!) == "1592 snippets · 2 errors · reloaded 01:00")
  }

  @Test func startedShowsTheTimeTheSameDayElseTheDate() {
    let utc = TimeZone(identifier: "UTC")!
    let status = DaemonStatus(startedAt: Date(timeIntervalSince1970: 3600))
    #expect(DaemonStatus().started() == nil)
    #expect(status.started(now: Date(timeIntervalSince1970: 7200), timeZone: utc) == "Started 01:00")
    #expect(status.started(now: Date(timeIntervalSince1970: 90000), timeZone: utc) == "Started Jan 1, 01:00")
  }

  @Test func menuTitleIsOneShortLine() {
    #expect(DaemonStatus.menuTitle("a\n  b\tc", limit: 10) == "a b c")
    #expect(DaemonStatus.menuTitle("abcdef", limit: 3) == "abc…")
  }
}

@Suite struct ClipboardStorageTests {
  @Test func readsTheHistorySavedAsJSONBefore() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".yaml").path
    try #"[{"text":"a","date":"2026-11-28T19:00:00Z","app":"com.example"}]"#.write(
      toFile: path, atomically: true, encoding: .utf8)
    let history = ClipboardHistory.read(path: path, size: 5)
    #expect(
      history.entries == [
        ClipboardEntry(text: "a", date: Date(timeIntervalSince1970: 1_795_892_400), app: "com.example")
      ])
  }

  @Test func savesAndReadsUnicodeAndMultilineText() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".yaml").path
    let entry = ClipboardEntry(text: "🙂 a: b\n  - c", date: Date(timeIntervalSince1970: 1_795_892_400))
    try ClipboardHistory(entries: [entry], size: 5).write(path: path)
    #expect(ClipboardHistory.read(path: path, size: 5).entries == [entry])
  }

  @Test func savesAndReadsImageAndFilesEntries() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".yaml").path
    let date = Date(timeIntervalSince1970: 1_795_892_400)
    let entries = [
      ClipboardEntry.image(at: "/i/a.png", width: 12, height: 8, date: date, app: "x"),
      ClipboardEntry.files(["/a/b.txt", "/a/c d.pdf"], date: date, app: nil),
    ]
    try ClipboardHistory(entries: entries, size: 5).write(path: path)
    let read = ClipboardHistory.read(path: path, size: 5).entries
    #expect(read == entries)
    #expect(read.map(\.text) == ["Image 12×8", "b.txt, c d.pdf"])
  }

  @Test func savesRedactedEntriesWithoutTheirTextAndPlainOnesWithoutTheFlag() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".yaml").path
    let date = Date(timeIntervalSince1970: 1_795_892_400)
    let entries = [ClipboardEntry.redacted(date: date, app: "x"), ClipboardEntry(text: "a", date: date)]
    try ClipboardHistory(entries: entries, size: 5).write(path: path)
    let saved = try entries.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
    #expect(saved.joined().components(separatedBy: "\"redacted\"").count == 2)
    #expect(ClipboardHistory.read(path: path, size: 5).entries == entries)
  }

  @Test func migratesTheYAMLFileOnce() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: directory) }
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    try "- text: a\n  date: 2026-11-28T19:00:00Z\n".write(
      toFile: directory + "/clipboard.yaml", atomically: true, encoding: .utf8)
    #expect(ClipboardHistory.read(path: directory + "/clipboard.sqlite", size: 5).entries.map(\.text) == ["a"])
    #expect(FileManager.default.fileExists(atPath: directory + "/clipboard.yaml.migrated"))
    #expect(!FileManager.default.fileExists(atPath: directory + "/clipboard.yaml"))
  }

  @Test func failsOnAFileThatIsNotADatabase() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    try "- text: a\n".write(toFile: path, atomically: true, encoding: .utf8)
    #expect(throws: (any Error).self) { try ClipboardHistory.load(path: path, size: 5) }
  }

  @Test func keepsTheOrderOfTheEntries() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    let date = Date(timeIntervalSince1970: 1_795_892_400)
    let entries = ["c", "a", "b"].map { ClipboardEntry(text: $0, date: date) }
    try ClipboardHistory(entries: entries, size: 5).write(path: path)
    try ClipboardHistory(entries: Array(entries.dropFirst()), size: 5).write(path: path)
    #expect(ClipboardHistory.read(path: path, size: 5).entries.map(\.text) == ["a", "b"])
  }
}

@Suite struct OpenMenuTests {
  private let home = "/Users/me"
  private func exists(_ directories: Set<String>, files: Set<String>) -> (String) -> Bool? {
    return { path in directories.contains(path) ? true : files.contains(path) ? false : nil }
  }

  @Test func listsTheExistingPathsByGroupWithoutDuplicates() {
    let groups = OpenMenu.groups(
      [
        ["/Users/me/.config/nailgun", "/Users/me/.config/nailgun/hotkeys.yaml", "/missing.yaml"],
        ["/Users/me/.config/nailgun/hotkeys.yaml", "/Users/me/snippets"], ["/missing"],
      ],
      home: home,
      isDirectory: exists(
        ["/Users/me/.config/nailgun", "/Users/me/snippets"], files: ["/Users/me/.config/nailgun/hotkeys.yaml"]))
    #expect(
      groups.map { $0.map(\.path) } == [
        ["/Users/me/.config/nailgun", "/Users/me/.config/nailgun/hotkeys.yaml"], ["/Users/me/snippets"],
      ])
  }

  @Test func titlesDirectoriesWithATrailingSlashAndTheHomeAsATilde() {
    let groups = OpenMenu.groups(
      [["/Users/me/.config/nailgun", "/Users/me/.config/nailgun/hotkeys.yaml", "/etc/hosts"]], home: home,
      isDirectory: exists(
        ["/Users/me/.config/nailgun"], files: ["/Users/me/.config/nailgun/hotkeys.yaml", "/etc/hosts"]))
    #expect(groups[0].map(\.title) == ["~/.config/nailgun/", "~/.config/nailgun/hotkeys.yaml", "/etc/hosts"])
    #expect(groups[0].map(\.isDirectory) == [true, false, false])
  }
}
