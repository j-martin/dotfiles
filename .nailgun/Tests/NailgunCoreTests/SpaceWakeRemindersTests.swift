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

  @Test func completesTheRemindersOfTheSpacesRemoved() {
    let items = [
      ReminderItem(id: "gone", name: "⏰ a: merged", body: "https://github.com/org/api/pull/7\n/s/a", completed: false),
      ReminderItem(id: "there", name: "⏰ b: merged", body: "/s/b", completed: false),
      ReminderItem(id: "done", name: "⏰ c: merged", body: "/s/c", completed: true),
      ReminderItem(id: "other", name: "Buy milk", body: "/s/d", completed: false),
    ]
    #expect(SpaceWakeReminders.ofRemovedSpaces(items) { $0 == "/s/b" } == [ReminderUpdate(id: "gone")])
  }
}
