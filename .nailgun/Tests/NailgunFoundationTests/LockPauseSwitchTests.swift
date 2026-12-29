import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct LockPauseSwitchTests {
  @Test func pausesUntilTurnedOff() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    let lockPause = LockPauseSwitch(storePath: path)
    #expect(lockPause.isEnabled)
    try lockPause.set(enabled: false)
    #expect(!LockPauseSwitch(storePath: path).isEnabled)
  }
}
