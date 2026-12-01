import Testing

@testable import NailgunCore

@Suite struct LaunchAgentTests {
  @Test func quitUnloadsTheAgentOfTheUser() {
    #expect(LaunchAgent.quitArguments(uid: 501) == ["bootout", "gui/501/dev.nailgun"])
  }

  @Test func startLoadsTheAgentFromItsPlist() {
    #expect(
      LaunchAgent.startArguments(uid: 501, plist: LaunchAgent.plistPath(home: "/Users/someone"))
        == ["bootstrap", "gui/501", "/Users/someone/Library/LaunchAgents/dev.nailgun.plist"])
  }
}
