import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct AgentSessionTests {
  let date = Date(timeIntervalSince1970: 1_800_000_000)

  private func session(_ id: String, updated: TimeInterval = 0, open: Bool = false, title: String? = nil)
    -> AgentSession
  {
    return AgentSession(
      tool: "claude", id: id, title: title, cwd: "/s/x", updated: date.addingTimeInterval(updated), open: open)
  }

  @Test func mergeKeepsTheRecordedAddsTheNewLatestFirst() {
    let merged = AgentSession.merge(
      [session("a", updated: 10)], found: [session("b", updated: 20)], openKeys: nil)
    #expect(merged.map(\.id) == ["b", "a"])
  }

  @Test func mergeUpdatesTheTitleAndKeepsTheLatestDate() {
    let merged = AgentSession.merge(
      [session("a", updated: 30, title: "old")], found: [session("a", updated: 10, title: "new")], openKeys: nil)
    #expect(merged == [session("a", updated: 30, title: "new")])
  }

  @Test func mergeMarksTheOpenOnesWhenTheSpaceShows() {
    let merged = AgentSession.merge(
      [session("a", open: true), session("b")], found: [], openKeys: ["claude:b"])
    #expect(merged.map(\.open) == [false, true])
  }

  @Test func mergeKeepsWhatWasOpenWhenTheSpaceDoesNotShow() {
    #expect(AgentSession.merge([session("a", open: true)], found: [], openKeys: nil).map(\.open) == [true])
  }

  @Test func readsBackWhatItWrites() throws {
    let written = session("a", open: true, title: "Fix: the login")
    let text = SpaceYAML.replace(key: "sessions", with: .list([written.value]), in: "name: x\n")
    #expect(try SpaceConfig.parse(text).sessions == [written])
  }

  @Test func resumesEachTool() {
    #expect(AgentSession(tool: "claude", id: "a", cwd: "/").resumeCommand == ["claude", "--resume=a"])
    #expect(AgentSession(tool: "copilot", id: "a", cwd: "/").resumeCommand == ["copilot", "--resume=a"])
    #expect(AgentSession(tool: "opencode", id: "a", cwd: "/").resumeCommand == ["opencode", "--session", "a"])
  }

  @Test func readsALabel() {
    #expect(AgentSession.labeled("copilot:x1", cwd: "/d") == AgentSession(tool: "copilot", id: "x1", cwd: "/d"))
    #expect(AgentSession.labeled("vim:x1", cwd: "/d") == nil)
  }

  @Test func namesClaudesProjectDirectory() {
    #expect(AgentSessionFinder.claudeDirectory(of: "/Users/jm/src/spaces/2026-x.y") == "-Users-jm-src-spaces-2026-x-y")
  }

  @Test func readsAClaudeSessionsDirectoryAndLastTitle() throws {
    let head = #"""
      {"type":"mode"}
      {"cwd":"/s/x/api","type":"user","message":{"role":"user","content":"fix the \"login\"\nplease"}}
      {"type":"ai-title","aiTitle":"First"}
      """#
    let tail = #"{"type":"custom-title","customTitle":"Renamed"}"#
    let read = try #require(AgentSessionFinder.parseClaude(head: head, tail: tail))
    #expect(read.cwd == "/s/x/api")
    #expect(read.title == "Renamed")
  }

  @Test func titlesAClaudeSessionWithoutTitleAfterItsFirstPrompt() throws {
    let head = #"{"cwd":"/s/x","message":{"role":"user","content":"fix the login\nplease"}}"#
    #expect(try #require(AgentSessionFinder.parseClaude(head: head, tail: "")).title == "fix the login")
  }

  @Test func readsACopilotWorkspace() {
    let text = "id: c1\ncwd: /s/x\nname: Add a picker\nupdated_at: 2026-11-24T18:52:23.468Z\n"
    let read = AgentSessionFinder.parseCopilot(text, id: "c1")
    #expect(read?.cwd == "/s/x")
    #expect(read?.title == "Add a picker")
    #expect(read?.updated != nil)
  }

  @Test func findsTheSessionsOfEachToolInTheDirectories() throws {
    let temp = try TemporaryDirectory()
    let home = temp.path
    let project = home + "/.claude/projects/" + AgentSessionFinder.claudeDirectory(of: "/s/x")
    try FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
    try #"{"cwd":"/s/x","type":"ai-title","aiTitle":"Fix"}"#.write(
      toFile: project + "/k1.jsonl", atomically: true, encoding: .utf8)
    let other = home + "/.claude/projects/" + AgentSessionFinder.claudeDirectory(of: "/s/xy")
    try FileManager.default.createDirectory(atPath: other, withIntermediateDirectories: true)
    try #"{"cwd":"/s/xy"}"#.write(toFile: other + "/k2.jsonl", atomically: true, encoding: .utf8)
    let copilot = home + "/.copilot/session-state/c1"
    try FileManager.default.createDirectory(atPath: copilot, withIntermediateDirectories: true)
    try "id: c1\ncwd: /s/x/api\nname: Pick\n".write(
      toFile: copilot + "/workspace.yaml", atomically: true, encoding: .utf8)
    let rows = #"[{"id":"o1","directory":"/s/x","title":"Plan","time_updated":1800000000000}]"#
    let finder = AgentSessionFinder(home: home) { _ in Data(rows.utf8) }
    let found = finder.sessions(in: ["/s/x"])
    #expect(found.map(\.key).sorted() == ["claude:k1", "copilot:c1", "opencode:o1"])
  }

  @Test func readsOpenCodeSessionsFromItsNewTableElseItsOldOne() {
    let rows = Data(#"[{"id":"o1","directory":"/s/x","title":"Plan","time_updated":1800000000000}]"#.utf8)
    let onlyOld = AgentSessionFinder(home: "/nowhere") { $0.contains("from session ") ? rows : nil }
    #expect(onlyOld.openCode(in: ["/s/x"]).map(\.key) == ["opencode:o1"])
    var asked: [String] = []
    let newer = AgentSessionFinder(home: "/nowhere") { query in
      asked.append(query)
      return query.contains("from session_v2 ") ? rows : nil
    }
    #expect(newer.openCode(in: ["/s/x"]).map(\.key) == ["opencode:o1"])
    #expect(asked.count == 1)
  }

  @Test func recordsTheSessionsOfASpaceAndWhichAreOpen() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    let rows = #"[{"id":"o1","directory":"\#(space.path)","title":"Plan","time_updated":1800000000000}]"#
    let finder = AgentSessionFinder(home: workspace.temp.path) { _ in Data(rows.utf8) }
    let terminals = [SessionTerminal(cwd: "/elsewhere", space: space.path, session: "claude:k9")]
    let recorded = try SpaceSessions.record([space], store: actions.store, finder: finder, terminals: terminals)
    #expect(recorded.first?.config.sessions.map(\.key).sorted() == ["claude:k9", "opencode:o1"])
    let reloaded = actions.store.load(space.path).config.sessions
    #expect(reloaded.first { $0.key == "claude:k9" }?.open == true)
    #expect(reloaded.first { $0.key == "opencode:o1" }?.open == false)
  }

  @Test func keepsTheOpenMarksWhileNoAgentRunsInTheSpace() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    let finder = AgentSessionFinder(home: workspace.temp.path) { _ in nil }
    let agent = [SessionTerminal(cwd: space.path, space: space.path, session: "claude:k9")]
    try SpaceSessions.record([space], store: actions.store, finder: finder, terminals: agent)
    let shell = [SessionTerminal(cwd: space.path, space: space.path)]
    let recorded = try SpaceSessions.record(
      [actions.store.load(space.path)], store: actions.store, finder: finder, terminals: shell)
    #expect(recorded.first?.config.sessions.map(\.open) == [true])
  }
}

@Suite struct SpaceResumeTests {
  let date = Date(timeIntervalSince1970: 1_800_000_000)

  private func space(_ name: String, _ sessions: [AgentSession]) -> Space {
    var config = SpaceConfig()
    config.sessions = sessions
    return Space(path: "/s/20270101-\(name)", config: config)
  }

  private func session(_ id: String, cwd: String = "/s/20270101-a", updated: TimeInterval? = nil, open: Bool = false)
    -> AgentSession
  {
    return AgentSession(
      tool: "claude", id: id, title: "T \(id)", cwd: cwd, updated: updated.map { date.addingTimeInterval($0) },
      open: open)
  }

  @Test func entriesAreEverySpacesSessionsLatestFirst() {
    let entries = SpaceResume.entries([
      space("a", [session("1", updated: 10), session("2")]), space("b", [session("3", updated: 20)]),
    ])
    #expect(entries.map(\.session.id) == ["3", "1", "2"])
  }

  @Test func lastIsTheOpenOnesNotRunning() {
    let a = space("a", [session("1", open: true), session("2", open: true), session("3")])
    #expect(SpaceResume.last(of: a, running: ["claude:2": "w1"]).map(\.id) == ["1"])
  }

  @Test func runningIsTheLabeledTerminalsByKey() {
    let terminals = [
      SessionTerminal(cwd: "/", session: "claude:1", address: "w1"), SessionTerminal(cwd: "/", address: "w2"),
    ]
    #expect(SpaceResume.running(terminals) == ["claude:1": "w1"])
  }

  @Test func labelShowsTheTitleDirectoryAndAge() {
    let entry = SpaceResume.Entry(
      space: space("a", []), session: session("1", cwd: "/s/20270101-a/api", updated: 0))
    #expect(
      SpaceResume.label(entry, withSpace: false, running: false, now: date.addingTimeInterval(7200))
        == "claude: T 1 · api · 2 h ago")
  }

  @Test func labelOfEverySpacesSessionsStartsWithTheSpace() {
    let entry = SpaceResume.Entry(space: space("a", []), session: session("1"))
    #expect(SpaceResume.label(entry, withSpace: true, running: true) == "a: claude: T 1 · running")
  }

  @Test func resumesInTheRootWhenItsDirectoryIsGone() {
    let a = space("a", [])
    #expect(SpaceResume.directory(of: session("1", cwd: "/gone"), in: a) { _ in false } == a.root)
    #expect(SpaceResume.directory(of: session("1", cwd: "/here"), in: a) { _ in true } == "/here")
  }

  @Test func programResumesThenStaysInZsh() {
    #expect(
      SpaceResume.program(session("k1"), shell: "/bin/zsh")
        == ["env", "__HOME_SYNC_QUIET=1", "zsh", "-i", "-c", "claude --resume=k1; exec zsh -i"])
  }

  @Test func aliasesRunResumeAndSessions() {
    #expect(SpaceCLI.commandTree.expand(["ag", "ru", "--last"]) == ["agents", "resume", "--last"])
    #expect(SpaceCLI.commandTree.expand(["ag", "se"]) == ["agents", "sessions"])
  }
}

@Suite struct SpaceSendTests {
  let space = Space(path: "/s/20270101-a")

  @Test func theAgentsOfASpaceAreLabeledWithItOrRunInIt() {
    let agents = [
      SpaceAgent(address: "w1", program: "claude", cwd: "/s/20270101-a/api"),
      SpaceAgent(address: "w2", program: "copilot", cwd: "/elsewhere", space: "/s/20270101-a"),
      SpaceAgent(address: "w3", program: "claude", cwd: "/s/20270101-ab"),
    ]
    #expect(SpaceSend.agents(of: space, among: agents).map(\.address) == ["w1", "w2"])
  }

  @Test func labelShowsTheProgramDirectoryAndStatus() {
    #expect(
      SpaceSend.label(SpaceAgent(address: "w1", program: "claude", cwd: "/s/20270101-a/api", status: "idle"), in: space)
        == "claude w1 · api · idle")
    #expect(
      SpaceSend.label(SpaceAgent(address: "w2", program: "opencode", cwd: "/x"), in: space) == "opencode w2 · (root)")
  }

  @Test func sdRunsSend() {
    #expect(SpaceCLI.commandTree.expand(["ag", "sd", "fix"]) == ["agents", "send", "fix"])
  }
}
