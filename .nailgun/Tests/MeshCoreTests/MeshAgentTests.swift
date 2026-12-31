import Testing

@testable import MeshCore

@Suite struct MeshAgentTests {
  @Test func readsALineOfSpaceAgents() {
    let agent = MeshAgent.parse("t2gz · 20261231-nailgun · opencode working", machine: "mac")
    #expect(
      agent == MeshAgent(machine: "mac", address: "t2gz", space: "20261231-nailgun", app: "opencode", status: "working")
    )
  }

  @Test func refusesWhatIsNotAnAgent() {
    #expect(MeshAgent.parse("No agent", machine: "mac") == nil)
    #expect(MeshAgent.parse("t1; rm · s · claude idle", machine: "mac") == nil)
  }

  @Test func putsTheAgentsNeedingTheUserFirst() {
    let agents = ["t1 · a · claude idle", "t2 · a · claude blocked", "t3 · a · claude working", "t4 · a · claude done"]
      .compactMap { MeshAgent.parse($0, machine: "mac") }
    #expect(MeshAgent.board(agents).map(\.address) == ["t2", "t3", "t4", "t1"])
  }

  @Test func attachesThroughALoginShell() {
    let agent = MeshAgent(machine: "mac", address: "t7", space: "s", app: "claude", status: "idle")
    #expect(
      agent.attachCommand == "exec \"${SHELL:-/bin/sh}\" -l -c 'PATH=\"$HOME/.local/bin:$PATH\" exec hc attach t7'")
  }
}
