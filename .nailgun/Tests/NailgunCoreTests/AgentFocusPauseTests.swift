import NailgunCore
import Testing

struct AgentFocusPauseTests {
  @Test func focusingAnAgentPausesOnce() {
    var pause = AgentFocusPause()
    #expect(pause.observe(herdrInFront: true, agentFocused: false) == nil)
    #expect(pause.observe(herdrInFront: true, agentFocused: true) == .pause)
    #expect(pause.observe(herdrInFront: true, agentFocused: true) == nil)
  }

  @Test func aShellPaneResumesAndAnAgentAgainPauses() {
    var pause = AgentFocusPause()
    _ = pause.observe(herdrInFront: true, agentFocused: true)
    #expect(pause.observe(herdrInFront: true, agentFocused: false) == .resume)
    #expect(pause.observe(herdrInFront: true, agentFocused: false) == nil)
    #expect(pause.observe(herdrInFront: true, agentFocused: true) == .pause)
  }

  @Test func leavingHerdrResumesWhatItPaused() {
    var pause = AgentFocusPause()
    _ = pause.observe(herdrInFront: true, agentFocused: true)
    #expect(pause.observe(herdrInFront: false, agentFocused: false) == .resume)
    #expect(pause.observe(herdrInFront: false, agentFocused: false) == nil)
  }

  @Test func leavingHerdrWithoutAPauseResumesNothing() {
    var pause = AgentFocusPause()
    _ = pause.observe(herdrInFront: true, agentFocused: false)
    #expect(pause.observe(herdrInFront: false, agentFocused: false) == nil)
  }

  @Test func comingBackToAnAgentPausesAgain() {
    var pause = AgentFocusPause()
    _ = pause.observe(herdrInFront: true, agentFocused: true)
    _ = pause.observe(herdrInFront: false, agentFocused: false)
    #expect(pause.observe(herdrInFront: true, agentFocused: true) == .pause)
  }
}
