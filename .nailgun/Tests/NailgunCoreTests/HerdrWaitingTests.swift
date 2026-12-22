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

  @Test func showsTheScreenOnceIdleLongEnough() {
    #expect(HerdrWaiting.display(waiting: ["a"], shown: ["a"], idleSeconds: 30, threshold: 30) == .screen)
  }

  @Test func showsAToastWhileTheUserWorks() {
    #expect(HerdrWaiting.display(waiting: ["a"], shown: [], idleSeconds: 29, threshold: 30) == .toast)
  }

  @Test func doesNotToastTheSameAgentsAgain() {
    #expect(HerdrWaiting.display(waiting: ["a"], shown: ["a", "b"], idleSeconds: 5, threshold: 30) == nil)
  }

  @Test func toastsANewWaitingAgent() {
    #expect(HerdrWaiting.display(waiting: ["a", "b"], shown: ["a"], idleSeconds: 5, threshold: 30) == .toast)
  }

  @Test func showsNothingWithoutWaitingAgents() {
    #expect(HerdrWaiting.display(waiting: [], shown: [], idleSeconds: 600, threshold: 30) == nil)
  }

  @Test func aToastIgnoresInputDuringItsGrace() {
    #expect(!HerdrWaiting.Display.toast.closes(shownFor: 0.5))
  }

  @Test func aToastClosesOnInputAfterItsGrace() {
    #expect(HerdrWaiting.Display.toast.closes(shownFor: 1))
  }

  @Test func theScreenClosesOnTheFirstInput() {
    #expect(HerdrWaiting.Display.screen.closes(shownFor: 0))
  }

  @Test func nothingShowsWhileTheUserPicksOrDictatesIdleAsItLooks() {
    #expect(HerdrWaiting.display(waiting: ["a"], shown: [], idleSeconds: 600, threshold: 30, busy: true) == nil)
    #expect(HerdrWaiting.display(waiting: ["a"], shown: [], idleSeconds: 5, threshold: 30, busy: true) == nil)
  }
}
