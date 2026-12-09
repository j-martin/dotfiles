import Foundation
import Testing

@testable import NailgunCore

@Suite struct SpaceWakeRemindersTests {
  @Test func makesAReminderPerWokenSpace() {
    let json = #"[{"at":"2027-01-01T00:00:00Z","name":"PLT-1 fix","path":"/s/x","reason":"api#7 approved by ana"}]"#
    #expect(
      SpaceWakeReminders.reminders(fromJSON: json)
        == [NewReminder(title: "⏰ PLT-1 fix woke: api#7 approved by ana", notes: "/s/x")])
  }

  @Test func readsNothingFromAnotherOutput() {
    #expect(SpaceWakeReminders.reminders(fromJSON: "nope") == nil)
  }
}
