import Foundation
import Testing

@testable import NailgunCore

@Suite struct CronExpressionTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
    return calendar
  }

  private func date(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
  }

  private func next(_ expression: String, after text: String) throws -> Date? {
    return try CronExpression(expression).next(after: date(text), calendar: calendar)
  }

  @Test func runsWeekdayMorningsInTheLocalTimeZone() throws {
    // 2026-11-27 is a Friday.
    #expect(try next("0 7 * * 1-5", after: "2026-11-27 06:59") == date("2026-11-27 07:00"))
    #expect(try next("0 7 * * 1-5", after: "2026-11-27 07:00") == date("2026-11-30 07:00"))
  }

  @Test func readsListsStepsAndNames() throws {
    #expect(try next("*/15 9-17 * * mon,wed", after: "2026-11-30 09:07") == date("2026-11-30 09:15"))
    #expect(try next("30 8 1 jan *", after: "2026-11-28 00:00") == date("2027-01-01 08:30"))
    #expect(try next("0 0 * * 7", after: "2026-11-28 12:00") == date("2026-11-29 00:00"))
  }

  @Test func runsWhenEitherRestrictedDayMatches() throws {
    // The 1st of the month, or any Monday.
    #expect(try next("0 12 1 * 1", after: "2026-11-28 13:00") == date("2026-11-30 12:00"))
    #expect(try next("0 12 1 * 1", after: "2026-11-30 13:00") == date("2026-12-01 12:00"))
  }

  @Test func buildsSimpleTimes() throws {
    let weekdays = try CronExpression(hour: 7, minute: 30, weekdays: [1, 5])
    #expect(weekdays.next(after: date("2026-11-28 08:00"), calendar: calendar) == date("2026-11-30 07:30"))
    let daily = try CronExpression(hour: 7, minute: 30, weekdays: [])
    #expect(daily.next(after: date("2026-11-28 08:00"), calendar: calendar) == date("2026-11-29 07:30"))
    #expect(CronExpression.weekday(named: "Monday") == 1)
  }

  @Test func rejectsMalformedExpressions() {
    for text in ["* * * *", "60 * * * *", "* 24 * * *", "*/0 * * * *", "5-1 * * * *", "* * * nope *"] {
      #expect(throws: CronExpression.ParseError.self, "\(text)") { try CronExpression(text) }
    }
  }
}
