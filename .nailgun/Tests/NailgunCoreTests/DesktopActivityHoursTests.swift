import Foundation
import Testing

@testable import NailgunCore

@Suite struct DesktopActivityHoursTests {
  private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
    return calendar
  }()

  private func at(_ value: String) -> Date {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: value)!
  }

  private func event(_ type: String, _ value: String) -> ActivityHours.Event {
    ActivityHours.Event(type: type, date: at(value))
  }

  private func hoursByDay(_ events: [ActivityHours.Event], now: String) -> [String: TimeInterval] {
    let formatter = DateFormatter()
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    let totals = ActivityHours.sumUnlocked(events, now: at(now), days: 7, calendar: calendar)
    return Dictionary(uniqueKeysWithValues: totals.map { (formatter.string(from: $0.day), $0.seconds / 3600) })
  }

  @Test func sumsIntervalsOnTheSameDay() {
    let events = [
      event("unlock", "2026-10-16 09:00"), event("lock", "2026-10-16 10:30"),
      event("unlock", "2026-10-16 13:00"), event("lock", "2026-10-16 14:00"),
    ]
    #expect(hoursByDay(events, now: "2026-10-16 20:00")["2026-10-16"] == 2.5)
  }

  @Test func splitsAnIntervalAcrossMidnight() {
    let events = [event("unlock", "2026-10-15 23:00"), event("lock", "2026-10-16 01:00")]
    let hours = hoursByDay(events, now: "2026-10-16 20:00")
    #expect(hours["2026-10-15"] == 1 && hours["2026-10-16"] == 1)
  }

  @Test func countsAnOpenIntervalUntilNow() {
    #expect(hoursByDay([event("unlock", "2026-10-16 18:00")], now: "2026-10-16 20:00")["2026-10-16"] == 2)
  }

  @Test func ignoresUnmatchedLocks() {
    let events = [
      event("lock", "2026-10-16 08:00"), event("unlock", "2026-10-16 09:00"),
      event("lock", "2026-10-16 10:00"), event("lock", "2026-10-16 11:00"),
    ]
    #expect(hoursByDay(events, now: "2026-10-16 20:00")["2026-10-16"] == 1)
  }

  @Test func returnsOnlyTheRequestedDaysOldestFirst() {
    let events = [event("unlock", "2026-10-01 09:00"), event("lock", "2026-10-01 10:00")]
    let totals = ActivityHours.sumUnlocked(events, now: at("2026-10-16 20:00"), days: 7, calendar: calendar)
    #expect(totals.map(\.day) == (10...16).map { at("2026-10-\($0) 00:00") })
    #expect(totals.allSatisfy { $0.seconds == 0 })
  }

  @Test func endsAnIntervalOnSleep() {
    let events = [
      event("unlock", "2026-11-11 11:27"), event("sleep", "2026-11-11 15:00"),
      event("unlock", "2026-11-12 08:35"), event("lock", "2026-11-12 09:35"),
    ]
    let hours = hoursByDay(events, now: "2026-11-12 20:00")
    #expect(hours["2026-11-11"] == 213.0 / 60 && hours["2026-11-12"] == 1)
  }

  @Test func parsesJSONLinesWithOffsetsAndUTC() throws {
    let text = """
      {"logger":"activity","type":"lock","timestamp":"2026-10-16T16:53:42-07:00"}

      {"logger":"activity","type":"unlock","timestamp":"2026-10-16T23:53:45Z"}
      """
    let events = try ActivityHours.parse(text)
    #expect(events.map(\.type) == ["lock", "unlock"])
    #expect(events[1].date.timeIntervalSince(events[0].date) == 3)
  }

  @Test func reportsTheLineNumberOfInvalidJSON() {
    #expect(throws: ActivityHours.ParseError(line: 2)) {
      try ActivityHours.parse("{\"type\":\"lock\"}\nnot json\n")
    }
  }

  @Test func keepsOnlyActivitySessionEvents() throws {
    let text = """
      {"logger":"activity","type":"unlock","timestamp":"2026-10-16T09:00:00-07:00"}
      {"logger":"meetingbar","level":"info","message":"Restarting MeetingBar","timestamp":"2026-10-16T09:01:00-07:00"}
      {"logger":"other","type":"lock","timestamp":"2026-10-16T09:30:00-07:00"}
      {"logger":"activity","type":"wake","timestamp":"2026-10-16T09:45:00-07:00"}
      {"logger":"activity","type":"sleep","timestamp":"2026-10-16T10:00:00-07:00"}
      {"logger":"activity","type":"shutdown","timestamp":"2026-10-16T11:00:00-07:00"}
      """
    #expect(try ActivityHours.parse(text).map(\.type) == ["unlock", "sleep", "shutdown"])
  }

  @Test func formatsHoursAndMinutes() {
    #expect(ActivityHours.format(2 * 3600 + 5 * 60 + 29) == " 2h05m")
    #expect(ActivityHours.format(12 * 3600 + 9 * 60) == "12h09m")
  }
}

@Suite struct DesktopActivityLoginTests {
  private let start = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func countsFromALogin() {
    let events = [
      ActivityHours.Event(type: "login", date: start),
      ActivityHours.Event(type: "lock", date: start.addingTimeInterval(3600)),
    ]
    let total = ActivityHours.sumUnlocked(events, now: start.addingTimeInterval(7200), days: 2).map(\.seconds)
      .reduce(0, +)
    #expect(total == 3600)
  }

  @Test func endsAtALogout() {
    let events = [
      ActivityHours.Event(type: "unlock", date: start),
      ActivityHours.Event(type: "logout", date: start.addingTimeInterval(60)),
    ]
    let total = ActivityHours.sumUnlocked(events, now: start.addingTimeInterval(7200), days: 2).map(\.seconds)
      .reduce(0, +)
    #expect(total == 60)
  }

  @Test func parsesLogins() throws {
    let line = #"{"logger":"activity","type":"login","timestamp":"2026-12-02T08:00:00-07:00"}"#
    #expect(try ActivityHours.parse(line).map(\.type) == ["login"])
  }

  @Test func picksTheLatestConsoleLogin() {
    let records = [
      (user: "me", line: "console", date: start), (user: "me", line: "ttys001", date: start.addingTimeInterval(9)),
      (user: "me", line: "console", date: start.addingTimeInterval(5)),
      (user: "other", line: "console", date: start.addingTimeInterval(20)),
    ]
    #expect(ActivityHours.consoleLogin(user: "me", records: records) == start.addingTimeInterval(5))
  }
}
