import Foundation
import Testing

@testable import NailgunCore

@Suite struct HerdrNotificationsTests {
  @Test func readsTheFolderOfTheLinesLoggedBeforeTheRename() throws {
    let line = #"{"date":0,"status":"done","terminal":"t1","title":"x","folder":"/a"}"#
    let notification = try JSONDecoder().decode(HerdrNotification.self, from: Data(line.utf8))
    #expect(notification.directory == "/a")
  }

  private func line(_ terminals: [[String: Any]]) -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["seq": 1, "terminals": terminals])
    return String(decoding: data, as: UTF8.self)
  }

  @Test func reportsTheTerminalsTurningBlockedOrDone() {
    var notifications = HerdrNotifications()
    #expect(notifications.notifications(line: line([["address": "t1", "status": "blocked"]])).isEmpty)
    #expect(notifications.notifications(line: line([["address": "t1", "status": "working"]])).isEmpty)
    let blocked = notifications.notifications(
      line: line([
        ["address": "t1", "status": "blocked", "status_ms": 1_800_000_000_000, "title": "fix tests", "cwd": "/src/a"]
      ]))
    #expect(
      blocked == [
        HerdrNotification(
          date: Date(timeIntervalSince1970: 1_800_000_000), status: "blocked", terminal: "t1", title: "fix tests",
          directory: "/src/a")
      ])
    #expect(notifications.notifications(line: line([["address": "t1", "status": "blocked"]])).isEmpty)
    let done = notifications.notifications(
      line: line([["address": "t1", "status": "done"]]), now: Date(timeIntervalSince1970: 1))
    #expect(done.map(\.status) == ["done"])
    #expect(done.first?.title == "fix tests")
  }

  @Test func titlesATerminalWithoutOneByItsAddress() {
    var notifications = HerdrNotifications()
    _ = notifications.notifications(line: line([["address": "t2", "status": "working"]]))
    #expect(notifications.notifications(line: line([["address": "t2", "status": "done"]])).first?.title == "t2")
  }

  @Test func ignoresOtherStatusesAndInvalidLines() {
    var notifications = HerdrNotifications()
    _ = notifications.notifications(line: line([["address": "t1", "status": "working"]]))
    #expect(notifications.notifications(line: line([["address": "t1", "status": "idle"]])).isEmpty)
    #expect(notifications.notifications(line: "not json").isEmpty)
  }

  @Test func readsTheStatusRecordsOfTheSnapshotAndTheEvents() {
    var notifications = HerdrNotifications()
    let snapshot: [String: Any] = [
      "result": [
        "terminals": [
          ["address": "t1", "status": ["app": "claude-code", "state": "working"], "title": "fix", "cwd": "/a"]
        ]
      ]
    ]
    #expect(notifications.notifications(line: json(snapshot)).isEmpty)
    let event: [String: Any] = [
      "jsonrpc": "2.0", "method": "event",
      "params": [
        "terminal": "t1", "type": "status",
        "data": ["status": ["app": "claude-code", "state": "done"], "status_ms": 1_800_000_000_000],
      ],
    ]
    #expect(
      notifications.notifications(line: json(event)) == [
        HerdrNotification(
          date: Date(timeIntervalSince1970: 1_800_000_000), status: "done", terminal: "t1", title: "fix",
          directory: "/a")
      ])
  }

  @Test func eventsWithoutStatusKeepTheLastOne() {
    var notifications = HerdrNotifications()
    _ = notifications.notifications(line: line([["address": "t1", "status": "done"]]))
    let labels: [String: Any] = [
      "method": "event", "params": ["terminal": "t1", "type": "labels", "data": ["labels": ["a": "b"]]],
    ]
    #expect(notifications.notifications(line: json(labels)).isEmpty)
    let done: [String: Any] = [
      "method": "event", "params": ["terminal": "t1", "type": "status", "data": ["status": ["state": "done"]]],
    ]
    #expect(notifications.notifications(line: json(done)).isEmpty)
  }

  private func json(_ object: [String: Any]) -> String {
    return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }

  @Test func writesAndReadsTheLogLatestFirst() throws {
    let first = HerdrNotification(
      date: Date(timeIntervalSince1970: 1), status: "done", terminal: "t1", title: "a", directory: "")
    let second = HerdrNotification(
      date: Date(timeIntervalSince1970: 2), status: "blocked", terminal: "t2", title: "b", directory: "/x")
    let content = try HerdrNotifications.line(first) + "\nbroken\n" + HerdrNotifications.line(second) + "\n"
    #expect(HerdrNotifications.parse(content) == [second, first])
    #expect(second.label == "Needs you")
  }
}

@Suite struct HerdrNotificationLogTests {
  private func notification(_ title: String, at seconds: Double) -> HerdrNotification {
    return HerdrNotification(
      date: Date(timeIntervalSince1970: seconds), status: "done", terminal: "t1", title: title, directory: "/src")
  }

  @Test func listsTheLatestFirstAndKeepsTheLatestWhenTrimmed() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("herdr-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let log = try HerdrNotificationLog(path: dir + "/nailgun.sqlite")
    for (index, title) in ["a", "b", "c"].enumerated() {
      try log.append(notification(title, at: 1_800_000_000 + Double(index)))
    }
    #expect(try log.notifications().map(\.title) == ["c", "b", "a"])
    try log.trim(keeping: 2)
    #expect(
      try HerdrNotificationLog(path: dir + "/nailgun.sqlite").notifications() == [
        notification("c", at: 1_800_000_002), notification("b", at: 1_800_000_001),
      ])
  }
}
