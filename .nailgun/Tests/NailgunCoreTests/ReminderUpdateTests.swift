import Foundation
import NailgunCore
import Testing

struct ReminderUpdateTests {
  @Test func decodesADueDateAndAlarm() throws {
    let update = try JSONDecoder().decode(
      ReminderUpdate.self, from: Data(#"{"id": "a", "due": 1700000000, "alarm": true}"#.utf8))
    #expect(update == ReminderUpdate(id: "a", due: 1_700_000_000, alarm: true))
    #expect(try JSONDecoder().decode(ReminderUpdate.self, from: Data(#""b""#.utf8)) == ReminderUpdate(id: "b"))
  }
}
