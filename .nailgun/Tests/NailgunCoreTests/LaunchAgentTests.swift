import Testing

@testable import NailgunCore

@Suite struct LaunchAgentTests {
  @Test func quitUnloadsTheAgentOfTheUser() {
    #expect(LaunchAgent.quitArguments(uid: 501) == ["bootout", "gui/501/dev.nailgun"])
  }

  @Test func startLoadsTheAgentFromItsPlist() {
    #expect(
      LaunchAgent.startArguments(uid: 501, plist: LaunchAgent.plistPath(home: "/Users/jm"))
        == ["bootstrap", "gui/501", "/Users/jm/Library/LaunchAgents/dev.nailgun.plist"])
  }
}
