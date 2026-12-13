import Testing

@testable import NailgunCore

@Suite struct HoldKeysTests {
  private let keys = HoldKeys(always: [99], whileRunning: ["com.example.Dictation": [118]])

  @Test func aKeyAlwaysPausing() {
    #expect(keys.pauses(99) { _ in false })
  }

  @Test func aKeyOfAnAppPausesOnlyWhileItRuns() {
    #expect(keys.pauses(118) { $0 == "com.example.Dictation" })
    #expect(!keys.pauses(118) { _ in false })
  }

  @Test func otherKeysNeverPause() {
    #expect(!keys.pauses(120) { _ in true })
  }

  @Test func listsEveryKeyThatCanPause() {
    #expect(keys.all == [99, 118])
  }
}
