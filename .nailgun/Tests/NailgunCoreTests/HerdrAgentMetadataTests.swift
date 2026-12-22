import Foundation
import NailgunFoundation
import Testing

@testable import NailgunCore

@Suite struct HerdrAgentMetadataTests {
  @Test func listsEveryKnownFieldOnItsOwnLine() throws {
    let details = try JSONDecoder().decode(
      HcDetails.self,
      from: Data(
        """
        {"created_ms": 1000, "name": "t1-review", "labels": {"jm.space": "/s/a", "jm.parent": "t0"},
         "foreground": {"argv": ["claude", "--resume"], "pid": 42, "name": "2.1.3"}}
        """.utf8))
    let agent = HcTerminal(
      address: "t1", agent: "claude", cwd: "/start", parent: "t0", status: "working", location: "a / 2")
    let text = HerdrAgentMetadata.text(
      agent: agent, details: details, cwd: "/live", description: "Fixing the login", space: "a",
      nowMs: 1000 + 3_600_000)
    #expect(
      text == """
        Summary: Fixing the login
        Agent: claude
        Terminal: t1 t1-review
        Status: working
        Started: 1h ago
        Herdr: a / 2
        Space: a
        Directory: /live
        Started in: /start
        Parent: t0
        Command: claude --resume
        Process: 42 (2.1.3)
        Label jm.parent: t0
        Label jm.space: /s/a
        """)
  }

  @Test func leavesOutWhatIsUnknown() {
    let text = HerdrAgentMetadata.text(
      agent: HcTerminal(address: "t1", cwd: "/a"), details: nil, cwd: "/a", description: "", space: nil, nowMs: 0)
    #expect(text == "Terminal: t1\nDirectory: /a")
  }
}
