import Foundation
import MinigunCore
import Testing

@testable import NailgunCore

struct PromptBufferTests {
  private let date = Date(timeIntervalSince1970: 1_796_000_000)
  private let later = Date(timeIntervalSince1970: 1_796_000_060)
  private let agent = PromptAgent(address: "t4", pid: 123, name: "reviewer", cwd: "/spaces/a", program: "claude-code")

  @Test func addStartsAGroupForTheAgent() {
    var buffer = PromptBuffer()
    buffer.add("fix @a.go#3", source: ["app": "Emacs"], for: agent, at: date)
    #expect(buffer.groups.count == 1)
    #expect(
      buffer.groups[0].agent == PromptBuffer.Agent(pid: 123, cwd: "/spaces/a", name: "claude-code", session: "reviewer")
    )
    #expect(buffer.groups[0].prompts[0].createdAt == "2026-11-30T00:53:20Z")
  }

  @Test func addAppendsToTheGroupOfTheSameAgent() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.add("two", source: [:], for: agent, at: later)
    #expect(buffer.groups.count == 1)
    #expect(buffer.groups[0].prompts.map(\.prompt) == ["one", "two"])
  }

  @Test func sessionNameIsTheAddressWithoutAName() {
    #expect(PromptAgent(address: "t9", pid: nil, name: nil).sessionName == "t9")
  }

  @Test func groupMatchesByPidFirst() {
    let buffer = PromptBuffer(groups: [
      PromptBuffer.Group(agent: PromptBuffer.Agent(pid: 7, session: "reviewer"), prompts: []),
      PromptBuffer.Group(agent: PromptBuffer.Agent(pid: 123, session: "other"), prompts: []),
    ])
    #expect(buffer.group(for: agent) == 1)
  }

  @Test func groupFallsBackToTheSessionNameWhenThePidIsGone() {
    let buffer = PromptBuffer(groups: [
      PromptBuffer.Group(agent: PromptBuffer.Agent(pid: 7, session: "reviewer"), prompts: [])
    ])
    #expect(buffer.group(for: agent) == 0)
  }

  @Test func groupMatchesNoOtherAgent() {
    let buffer = PromptBuffer(groups: [
      PromptBuffer.Group(agent: PromptBuffer.Agent(pid: 7, session: "t1"), prompts: [])
    ])
    #expect(buffer.group(for: agent) == nil)
  }

  @Test func unsentLeavesOutTheSentPrompts() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.markSent(group: 0, at: date)
    buffer.add("two", source: [:], for: agent, at: later)
    #expect(buffer.groups[0].unsent.map(\.prompt) == ["two"])
  }

  @Test func markSentStampsOnlyTheUnsentPrompts() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.markSent(group: 0, at: date)
    buffer.add("two", source: [:], for: agent, at: later)
    buffer.markSent(group: 0, at: later)
    #expect(buffer.groups[0].prompts.map(\.sentAt) == ["2026-11-30T00:53:20Z", "2026-11-30T00:54:20Z"])
  }

  @Test func markSentWithACountLeavesTheLaterPromptsUnsent() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.add("two", source: [:], for: agent, at: date)
    buffer.markSent(group: 0, count: 1, at: later)
    #expect(buffer.groups[0].unsent.map(\.prompt) == ["two"])
  }

  @Test func messageJoinsThePromptsWithBlankLines() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.add("two\nlines", source: [:], for: agent, at: later)
    #expect(PromptBuffer.message(buffer.groups[0].unsent) == "one\n\ntwo\nlines")
  }

  @Test func yamlRoundTrips() throws {
    var buffer = PromptBuffer()
    buffer.add("fix @a.go#3", source: ["file": "/a.go", "line": "3"], for: agent, at: date)
    buffer.markSent(group: 0, at: later)
    buffer.add("then this", source: [:], for: agent, at: later)
    #expect(try PromptBuffer.parse(buffer.yaml()) == buffer)
  }

  @Test func yamlWritesAnEmptySentAtUntilSent() throws {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    #expect(try buffer.yaml().contains("sentAt: ''"))
  }

  @Test func parseReadsTheAgentObject() throws {
    let text = """
      - agent: { pid: 12345, cwd: /spaces/a, name: claude-code, session: reviewer }
        prompts:
          - createdAt: "2026-12-01T00:53:20Z"
            source: {}
            prompt: what was typed
            sentAt: ""
      """
    let buffer = try PromptBuffer.parse(text)
    #expect(buffer.groups[0].agent.cwd == "/spaces/a")
    #expect(buffer.group(for: agent) == 0)
  }

  @Test func yamlWritesTheAgentObject() throws {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    let text = try buffer.yaml()
    #expect(text.contains("agent:") && text.contains("session: reviewer") && !text.contains("agentPid"))
  }

  @Test func orphansAreTheUnsentGroupsOfAgentsNoLongerLive() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.add("two", source: [:], for: PromptAgent(address: "t9", pid: 9, name: nil), at: date)
    buffer.add("three", source: [:], for: PromptAgent(address: "t8", pid: 8, name: nil), at: date)
    buffer.markSent(group: 2, at: date)
    #expect(buffer.orphans(live: [agent]) == [1])
  }

  @Test func discardUnsentDropsAGroupLeftEmpty() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.discardUnsent(group: 0)
    #expect(buffer.groups.isEmpty)
  }

  @Test func discardUnsentKeepsTheSentPrompts() {
    var buffer = PromptBuffer()
    buffer.add("one", source: [:], for: agent, at: date)
    buffer.markSent(group: 0, at: date)
    buffer.add("two", source: [:], for: agent, at: later)
    buffer.discardUnsent(group: 0)
    #expect(buffer.groups[0].prompts.map(\.prompt) == ["one"])
  }

  @Test func parseReadsTheDocumentedFormat() throws {
    let text = """
      - agentPid: 12345
        sessionName: reviewer
        prompts:
          - createdAt: "2026-11-30T00:53:20Z"
            source: { app: Emacs }
            prompt: what was typed
            sentAt: ""
      """
    let buffer = try PromptBuffer.parse(text)
    #expect(buffer.groups[0].agent.pid == 12345)
    #expect(buffer.groups[0].unsent.map(\.prompt) == ["what was typed"])
  }

  @Test func parseReadsAnEmptyFile() throws {
    #expect(try PromptBuffer.parse("") == PromptBuffer())
  }
}

struct HerdrAgentSpaceTests {
  private let spaceA = Space(path: "/spaces/20261205-a")
  private let catchall = Space(path: "/spaces/catchall")

  private func which(_ path: String) -> [SpaceStore.Match] {
    return path.hasPrefix(spaceA.path) ? [SpaceStore.Match(space: spaceA, path: path)] : []
  }

  @Test func labelWins() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: "/spaces/catchall", cwd: "/spaces/20261205-a", spaces: [spaceA, catchall], layout: nil,
      which: which)
    #expect(space == catchall)
  }

  @Test func theHerdrSpaceHoldingTheTerminalComesNext() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(
        id: "c", name: "catchall", folder: "/spaces/catchall",
        tabs: [HerdrTab(terminals: [HerdrTerminal(terminal: "t1")])])
    ])
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/spaces/20261205-a", spaces: [spaceA, catchall], layout: layout, which: which)
    #expect(space == catchall)
  }

  @Test func theFolderComesLast() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/spaces/20261205-a/infra", spaces: [spaceA, catchall], layout: nil,
      which: which)
    #expect(space == spaceA)
  }

  @Test func noSpaceWithoutAnyClue() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/elsewhere", spaces: [spaceA, catchall], layout: nil, which: which)
    #expect(space == nil)
  }
}
