import Testing

@testable import NailgunCore

@Suite struct HerdrWaitingTests {
  @Test func listsTheLiveBlockedAgentsWithTheirPlace() {
    let terminals = [
      HcTerminal(address: "t1", agent: "claude-code", status: "blocked", location: "dotfiles / 2"),
      HcTerminal(address: "t2", agent: "claude-code", status: "working", location: "api / 1"),
      HcTerminal(address: "t3", agent: "copilot", state: "dead", status: "blocked"),
    ]
    #expect(HerdrWaiting.lines(terminals) == ["claude-code · dotfiles / 2"])
  }

  @Test func showsOnlyOnceIdleLongEnough() {
    #expect(!HerdrWaiting.shows(waiting: ["a"], idleSeconds: 59, threshold: 60))
    #expect(HerdrWaiting.shows(waiting: ["a"], idleSeconds: 60, threshold: 60))
  }

  @Test func doesNotShowWithoutWaitingAgents() {
    #expect(!HerdrWaiting.shows(waiting: [], idleSeconds: 600, threshold: 60))
  }
}
