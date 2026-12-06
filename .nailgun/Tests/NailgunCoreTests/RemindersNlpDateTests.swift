import Foundation
import Testing

@testable import NailgunCore

/// Tuesday 2026-10-27 06:00 local time.
private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: 6, minute: 0))!

private func format(_ date: Date?) -> String? {
  guard let date else {
    return nil
  }
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.dateFormat = "yyyy-MM-dd HH:mm"
  return formatter.string(from: date)
}

@Suite struct RemindersNlpDateTests {
  @Test(arguments: [
    ("Yesterday at 10:54", "2026-10-26 10:54"),
    ("Tomorrow at 1:30 PM", "2026-10-28 13:30"),
    ("Today at 12:15 AM", "2026-10-27 00:15"),
    ("Friday at 09:00", "2026-10-30 09:00"),
    ("Nov 3rd at 14:00", "2026-11-03 14:00"),
  ])
  func parsesSlackDates(text: String, expected: String) {
    #expect(format(NlpDate.parseSlack(text, now: now)) == expected)
  }

  @Test func slackUnknownDateIsNil() {
    #expect(NlpDate.parseSlack("Someday at 10:00", now: now) == nil)
    #expect(NlpDate.parseSlack("Tomorrow", now: now) == nil)
  }

  @Test(arguments: [
    ("call bob at 7", "2026-10-27 19:00"),
    ("call bob at 1", "2026-10-27 13:00"),
    ("call bob at 07", "2026-10-27 07:00"),
    ("call bob at 0730", "2026-10-27 07:30"),
    ("call bob tomorrow at 9:30", "2026-10-28 21:30"),
    ("call bob at 12", "2026-10-27 12:00"),
    ("call bob 14:30", "2026-10-27 14:30"),
    ("call bob 7am", "2026-10-27 07:00"),
    ("call bob 7pm", "2026-10-27 19:00"),
    ("call bob 12am", "2026-10-28 00:00"),
    ("call bob in 30m", "2026-10-27 06:30"),
    ("call bob tonight", "2026-10-27 20:00"),
    ("call bob tomorrow", "2026-10-28 09:00"),
    ("call bob fri at 14:30", "2026-10-30 14:30"),
    ("call bob tue", "2026-11-03 09:00"),
  ])
  func parsesDueDates(text: String, expected: String) {
    let parsed = NlpDate.parse(text, now: now)
    #expect(parsed.title == "call bob")
    #expect(format(parsed.due) == expected)
  }

  @Test(arguments: [
    "tomorrow", "Tomorrow", "tmr", "tmrw", "tmw", "tom", "tomo", "2moro", "2morrow", "tommorow", "tomorow", "tommorrow",
    "tomorrw", "tomrrow", "tomrorow", "tomorrwo", "tmorrow", "tomorroe",
  ])
  func parsesTomorrowAndItsTypos(word: String) {
    let parsed = NlpDate.parse("call bob \(word)", now: now)
    #expect(parsed.title == "call bob")
    #expect(format(parsed.due) == "2026-10-28 09:00")
  }

  @Test(arguments: ["buy tomatoes", "call bob tonight", "pay the tow", "fix the tools", "get the tram"])
  func doesNotTakeOtherWordsForTomorrow(text: String) {
    #expect(format(NlpDate.parse(text, now: now).due) != "2026-10-28 09:00")
  }

  @Test func textWithoutDateIsReturnedUntouched() {
    let parsed = NlpDate.parse("call bob", now: now)
    #expect(parsed.title == "call bob")
    #expect(parsed.due == nil)
  }
}
