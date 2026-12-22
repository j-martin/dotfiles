import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct AgentSessionProcessTests {
  @Test func readsTheSessionClaudeRecordsForItsProcess() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: home) }
    try FileManager.default.createDirectory(atPath: home + "/.claude/sessions", withIntermediateDirectories: true)
    try Data(#"{"pid":284,"sessionId":"abc-1"}"#.utf8).write(
      to: URL(fileURLWithPath: home + "/.claude/sessions/284.json"))
    #expect(AgentSessionProcess.label(argv: ["claude", "--model", "opus"], pid: 284, home: home) == "claude:abc-1")
  }

  @Test func readsTheSessionAnAgentResumes() {
    #expect(AgentSessionProcess.label(argv: ["copilot", "--resume=s-1"], pid: 1, home: "/none") == "copilot:s-1")
    #expect(AgentSessionProcess.label(argv: ["/opt/bin/opencode", "--session", "s-2"], pid: nil) == "opencode:s-2")
    #expect(AgentSessionProcess.label(argv: ["claude", "--resume", "s-3"], pid: 9, home: "/none") == "claude:s-3")
  }

  @Test func knowsNoSessionOfAnotherProgramOrAFreshAgent() {
    #expect(AgentSessionProcess.label(argv: ["zsh", "--session", "x"], pid: 1, home: "/none") == nil)
    #expect(AgentSessionProcess.label(argv: ["copilot"], pid: 1, home: "/none") == nil)
    #expect(AgentSessionProcess.label(argv: [], pid: 1, home: "/none") == nil)
  }
}
