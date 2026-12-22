import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct AgentFocusPauseSwitchTests {
  private func storePath() -> String {
    return FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())-nailgun.sqlite").path
  }

  @Test func followsTheSettingUntilTurnedOnOrOff() throws {
    let path = storePath()
    #expect(AgentFocusPauseSwitch(storePath: path).isEnabled(setting: true))
    #expect(!AgentFocusPauseSwitch(storePath: path).isEnabled(setting: false))
    try AgentFocusPauseSwitch(storePath: path).set(enabled: false)
    #expect(!AgentFocusPauseSwitch(storePath: path).isEnabled(setting: true))
    try AgentFocusPauseSwitch(storePath: path).set(enabled: true)
    #expect(AgentFocusPauseSwitch(storePath: path).isEnabled(setting: false))
  }
}
