import Testing

@testable import NailgunCore

@Suite struct ScratchAgentTests {
  @Test func passesTheTextAsAnArgument() {
    let argv = ScratchAgent.argv(prompt: "fix `this`; rm -rf $HOME")
    #expect(argv.last == "fix `this`; rm -rf $HOME")
  }

  @Test func editsThePromptFirst() {
    #expect(ScratchAgent.argv(prompt: "x").contains { $0.hasPrefix("atmp --edit ") })
  }

  @Test func runsTheAgentInThisSpace() {
    #expect(ScratchAgent.argv(prompt: "x").contains("__AGENT_RUN_HERE=1"))
  }
}
