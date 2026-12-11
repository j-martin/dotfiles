import Foundation
import Testing

@testable import NailgunCore

@Suite struct SpaceWakeRemindersTests {
  @Test func makesAReminderPerWokenSpace() {
    let json = #"[{"at":"2027-01-01T00:00:00Z","name":"PLT-1 fix","path":"/s/x","reason":"api#7 approved by ana"}]"#
    #expect(
      SpaceWakeReminders.reminders(fromJSON: json)
        == [NewReminder(title: "⏰ PLT-1 fix: api#7 approved by ana", notes: "/s/x")])
  }

  @Test func linksThePRsItIsAbout() {
    let url = "https://github.com/org/api/pull/7"
    let json = #"[{"at":"","links":["https://github.com/org/api/pull/7"],"name":"a","path":"/s/a","reason":"merged"}]"#
    #expect(
      SpaceWakeReminders.reminders(fromJSON: json)
        == [NewReminder(title: "⏰ a: merged", notes: url + "\n/s/a", url: url)])
  }

  @Test func readsNothingFromAnotherOutput() {
    #expect(SpaceWakeReminders.reminders(fromJSON: "nope") == nil)
  }
}
