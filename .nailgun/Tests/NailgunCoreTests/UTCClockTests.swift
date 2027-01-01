import Foundation
import Testing

@testable import NailgunCore

@Suite struct UTCClockTests {
  @Test func showsTheHourAndMinuteInUTC() {
    #expect(UTCClock.title(for: Date(timeIntervalSince1970: 3_600 * 14 + 60 * 5 + 30)) == "14:05 UTC")
  }

  @Test func waitsUntilTheNextMinute() {
    #expect(UTCClock.secondsToNextMinute(from: Date(timeIntervalSince1970: 125)) == 55)
  }
}
