import Foundation
import Testing

@testable import NailgunCore

@Suite struct HomeAutomationTests {
  @Test func callsTurnPausingMusicOnAndRestoreTheVolumeOff() {
    #expect(HomeAutomation.before(id: "office_call_on") == [.pauseMusic])
    #expect(HomeAutomation.before(id: "office_call_off") == [.setDefaultVolume])
    #expect(HomeAutomation.before(id: "desk_on") == [])
  }

  @Test func retriesASceneWhileTheNetworkIsNotUpYet() {
    #expect(HomeAutomation.isTransient(urlErrorCode: -1009))
    #expect(HomeAutomation.isTransient(urlErrorCode: -1001))
    #expect(!HomeAutomation.isTransient(urlErrorCode: -1011))
    #expect(HomeAutomation.retryDelays.reduce(0, +) <= 60)
  }

  @Test func namesASceneFromItsIdWhenItsNameIsUnknown() {
    #expect(HomeAutomation.title(id: "office_call_on") == "Office call on")
  }

  @Test func turningTheDeskOffSleepsTheMac() {
    #expect(HomeAutomation.after(id: "desk_off") == [.pauseMusic, .sleepMac])
    #expect(HomeAutomation.after(id: "desk_on") == [])
  }

  @Test func scenesAreTheSceneStatesSortedByName() throws {
    let states = """
      [
        {"entity_id": "scene.office_call_on", "attributes": {"friendly_name": "Office - Call - On"}},
        {"entity_id": "light.office", "attributes": {"friendly_name": "Office"}},
        {"entity_id": "scene.coffee_on", "attributes": {"friendly_name": "Kitchen - Coffee Time"}},
        {"entity_id": "scene.desk_off", "attributes": {}}
      ]
      """
    #expect(
      try HomeAutomation.scenes(states: Data(states.utf8)) == [
        HomeAutomation.Scene(id: "desk_off", name: "Desk off"),
        HomeAutomation.Scene(id: "coffee_on", name: "Kitchen - Coffee Time"),
        HomeAutomation.Scene(id: "office_call_on", name: "Office - Call - On"),
      ])
  }

  @Test func scenesFailOnAnAnswerThatIsNotStates() {
    #expect(throws: (any Error).self) { try HomeAutomation.scenes(states: Data(#"{"message":"x"}"#.utf8)) }
  }
}
