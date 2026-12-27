import Testing

@testable import NailgunCore

@Suite struct LaunchAgentTests {
  @Test func quitUnloadsTheAgentOfTheUser() {
    #expect(LaunchAgent.quitArguments(uid: 501) == ["bootout", "gui/501/ca.jmartin.nailgun"])
  }

  @Test func startLoadsTheAgentFromItsPlist() {
    #expect(
      LaunchAgent.startArguments(uid: 501, plist: LaunchAgent.plistPath(home: "/Users/someone"))
        == ["bootstrap", "gui/501", "/Users/someone/Library/LaunchAgents/ca.jmartin.nailgun.plist"])
  }

  @Test func theDaemonIsTheAppsBinaryRunStandalone() {
    #expect(
      LaunchAgent.daemonCommand(home: "/Users/someone")
        == "/Users/someone/Applications/Nailgun.app/Contents/MacOS/nailgun daemon --standalone")
  }
}
