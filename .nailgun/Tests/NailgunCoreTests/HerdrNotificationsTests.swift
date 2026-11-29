import Foundation
import Testing

@testable import NailgunCore

@Suite struct HerdrNotificationsTests {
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
          folder: "/src/a")
      ])
    #expect(notifications.notifications(line: line([["address": "t1", "status": "blocked"]])).isEmpty)
    let done = notifications.notifications(
      line: line([["address": "t1", "status": "done"]]), now: Date(timeIntervalSince1970: 1))
    #expect(done.map(\.status) == ["done"])
    #expect(done.first?.title == "t1")
  }

  @Test func ignoresOtherStatusesAndInvalidLines() {
    var notifications = HerdrNotifications()
    _ = notifications.notifications(line: line([["address": "t1", "status": "working"]]))
    #expect(notifications.notifications(line: line([["address": "t1", "status": "idle"]])).isEmpty)
    #expect(notifications.notifications(line: "not json").isEmpty)
  }

  @Test func writesAndReadsTheLogLatestFirst() throws {
    let first = HerdrNotification(
      date: Date(timeIntervalSince1970: 1), status: "done", terminal: "t1", title: "a", folder: "")
    let second = HerdrNotification(
      date: Date(timeIntervalSince1970: 2), status: "blocked", terminal: "t2", title: "b", folder: "/x")
    let content = try HerdrNotifications.line(first) + "\nbroken\n" + HerdrNotifications.line(second) + "\n"
    #expect(HerdrNotifications.parse(content) == [second, first])
    #expect(second.label == "Needs you")
  }
}
