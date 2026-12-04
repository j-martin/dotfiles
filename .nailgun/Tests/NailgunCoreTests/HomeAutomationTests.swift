import Foundation
import Testing

@testable import NailgunCore

@Suite struct HomeAutomationTests {
  @Test func callsTurnPausingMusicOnAndRestoreTheVolumeOff() {
    #expect(HomeAutomation.before(scene: "office_call", command: "on") == [.pauseMusic])
    #expect(HomeAutomation.before(scene: "office_call", command: "off") == [.setDefaultVolume])
    #expect(HomeAutomation.before(scene: "desk", command: "on") == [])
  }

  @Test func retriesASceneWhileTheNetworkIsNotUpYet() {
    #expect(HomeAutomation.isTransient(urlErrorCode: -1009))
    #expect(HomeAutomation.isTransient(urlErrorCode: -1001))
    #expect(!HomeAutomation.isTransient(urlErrorCode: -1011))
    #expect(HomeAutomation.retryDelays.reduce(0, +) <= 60)
  }

  @Test func namesTheSceneForItsAlert() {
    #expect(HomeAutomation.title(scene: "office_call", command: "on") == "Office call on")
  }

  @Test func turningTheDeskOffSleepsTheMac() {
    #expect(HomeAutomation.after(scene: "desk", command: "off") == [.pauseMusic, .sleepMac])
    #expect(HomeAutomation.after(scene: "desk", command: "on") == [])
  }

  @Test func scenesDecodeFromTheSettings() throws {
    let json = #"[{"name":"desk","command":"off"}]"#
    #expect(
      try JSONDecoder().decode([HomeAutomation.Scene].self, from: Data(json.utf8))
        == [HomeAutomation.Scene(name: "desk", command: "off")])
  }

  @Test func sceneTitleIsItsAlertTitle() {
    #expect(HomeAutomation.Scene(name: "office_light", command: "off").title == "Office light off")
  }
}
