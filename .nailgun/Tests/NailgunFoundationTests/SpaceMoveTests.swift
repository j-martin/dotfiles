import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceMoveTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func namesClaudeProjectsLikeClaudeCode() {
    #expect(SpaceMove.claudeProjectName("/Users/me/src/spaces/2026_x.y") == "-Users-me-src-spaces-2026-x-y")
  }

  @Test func movesAWorktreeWithItsTicketAndSessions() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(
      typed: "PLT-1 fix", date: date, repositories: [RepositoryRequest(repository: repository)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repositories: [])
    let projects = try workspace.temp.directory("claude-projects")
    let old = source.path + "/api-plt-1"
    try FileManager.default.createDirectory(
      atPath: projects + "/" + SpaceMove.claudeProjectName(old), withIntermediateDirectories: true)
    let moved = try #require(
      try SpaceMove(actions: actions, terminals: FakeTerminals(), claudeProjects: projects).move(
        ["api-plt-1"], from: source, to: target))
    #expect(SpaceGit.branch(at: target.path + "/api-plt-1") == "feat/PLT-1/fix")
    #expect(!FileManager.default.fileExists(atPath: old))
    #expect(moved.config.repositories.map(\.path) == ["api-plt-1"])
    #expect(moved.config.tasks.map(\.key).contains("PLT-1"))
    #expect(actions.store.load(source.path).config.repositories.isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: projects + "/" + SpaceMove.claudeProjectName(target.path + "/api-plt-1")))
  }

  @Test func movesAWorktreeUnderAFreeName() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/docs")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try workspace.worktree(repository, in: try actions.create(typed: "one", date: date, repositories: []))
    let target = try workspace.worktree(repository, in: try actions.create(typed: "two", date: date, repositories: []))
    let moved = try #require(
      try SpaceMove(actions: actions, terminals: FakeTerminals(), claudeProjects: workspace.temp.path).move(
        ["docs"], from: source, to: target))
    #expect(SpaceGit.branch(at: target.path + "/docs-2") == source.directory + "/docs")
    #expect(Set(moved.config.repositories.map(\.path)) == ["docs", "docs-2"])
  }

  @Test func labelsItsTerminalsWithTheTargetAndSendsShellsAlong() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(
      typed: "PLT-1 fix", date: date, repositories: [RepositoryRequest(repository: repository)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repositories: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: source.path + "/api-plt-1/src"),
      SpaceTerminal(address: "t2", cwd: source.path + "/api-plt-1", agent: "claude-code", status: "done"),
      SpaceTerminal(address: "t3", cwd: source.path),
    ]
    try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
      ["api-plt-1"], from: source, to: target)
    #expect(terminals.labels == ["t1": target.path, "t2": target.path])
    #expect(terminals.sent == ["t1": ["cd \(Shell.quote(target.path + "/api-plt-1/src"))"]])
  }

  @Test func restartsAnIdleAgentWithASessionInTheNewDirectory() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(
      typed: "PLT-1 fix", date: date, repositories: [RepositoryRequest(repository: repository)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repositories: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(
        address: "t1", cwd: source.path + "/api-plt-1", agent: "claude-code", status: "done",
        session: "claude:s1")
    ]
    try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
      ["api-plt-1"], from: source, to: target)
    #expect(
      terminals.restarted == ["t1": "cd \(Shell.quote(target.path + "/api-plt-1")) && claude --resume='s1'"])
  }

  @Test func refusesWhileAnAgentWorksInAMovedDirectory() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(
      typed: "PLT-1 fix", date: date, repositories: [RepositoryRequest(repository: repository)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repositories: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(
        address: "t1", cwd: source.path + "/api-plt-1/src", agent: "claude-code", status: "working")
    ]
    #expect(
      try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
        ["api-plt-1"], from: source, to: target) == nil)
    #expect(FileManager.default.fileExists(atPath: source.path + "/api-plt-1"))
  }
}

@Suite struct SpaceTerminalTests {
  @Test func takesAShellReportedAsAnAgentForAShell() {
    #expect(HerdrTerminals.agent("zsh").isEmpty)
  }

  @Test func keepsAnAgent() {
    #expect(HerdrTerminals.agent("claude-code") == "claude-code")
  }

  @Test func resumesTheSessionOfAKnownAgent() {
    let terminal = SpaceTerminal(address: "t1", cwd: "/x", session: "opencode:s2")
    #expect(terminal.resumeCommand(in: "/y") == "cd '/y' && opencode --session 's2'")
  }

  @Test func cannotResumeWithoutASession() {
    #expect(SpaceTerminal(address: "t1", cwd: "/x", session: "vim:1").resumeCommand(in: "/y") == nil)
    #expect(SpaceTerminal(address: "t1", cwd: "/x").resumeCommand(in: "/y") == nil)
  }
}

@Suite struct ShellQuoteTests {
  @Test func quotesForAPOSIXShell() {
    #expect(Shell.quote("/a b/it's") == "'/a b/it'\\''s'")
  }
}
