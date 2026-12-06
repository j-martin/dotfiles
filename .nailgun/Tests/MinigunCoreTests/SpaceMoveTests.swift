import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceMoveTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func namesClaudeProjectsLikeClaudeCode() {
    #expect(SpaceMove.claudeProjectName("/Users/me/src/spaces/2026_x.y") == "-Users-me-src-spaces-2026-x-y")
  }

  @Test func movesAWorktreeWithItsTicketAndSessions() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repos: [])
    let projects = try workspace.temp.folder("claude-projects")
    let old = source.path + "/api-feat-plt-1-fix"
    try FileManager.default.createDirectory(
      atPath: projects + "/" + SpaceMove.claudeProjectName(old), withIntermediateDirectories: true)
    let moved = try #require(
      try SpaceMove(actions: actions, terminals: FakeTerminals(), claudeProjects: projects).move(
        ["api-feat-plt-1-fix"], from: source, to: target))
    #expect(SpaceGit.branch(at: target.path + "/api-feat-plt-1-fix") == "feat/PLT-1/fix")
    #expect(!FileManager.default.fileExists(atPath: old))
    #expect(moved.config.repos.map(\.path) == ["api-feat-plt-1-fix"])
    #expect(moved.config.tasks.map(\.key).contains("PLT-1"))
    #expect(actions.store.load(source.path).config.repos.isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: projects + "/" + SpaceMove.claudeProjectName(target.path + "/api-feat-plt-1-fix")))
  }

  @Test func recreatesASymlinkUnderAFreeName() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/docs")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "one", date: date, repos: [RepoRequest(repo: repo, kind: .symlink)])
    let target = try actions.create(typed: "two", date: date, repos: [RepoRequest(repo: repo, kind: .symlink)])
    let moved = try #require(
      try SpaceMove(actions: actions, terminals: FakeTerminals(), claudeProjects: workspace.temp.path).move(
        ["docs"], from: source, to: target))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: target.path + "/docs-2") == repo.path)
    #expect(Set(moved.config.repos.map(\.path)) == ["docs", "docs-2"])
  }

  @Test func labelsItsTerminalsWithTheTargetAndSendsShellsAlong() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repos: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: source.path + "/api-feat-plt-1-fix/src"),
      SpaceTerminal(address: "t2", cwd: source.path + "/api-feat-plt-1-fix", agent: "claude-code", status: "done"),
      SpaceTerminal(address: "t3", cwd: source.path),
    ]
    try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
      ["api-feat-plt-1-fix"], from: source, to: target)
    #expect(terminals.labels == ["t1": target.path, "t2": target.path])
    #expect(terminals.sent == ["t1": ["cd \(Shell.quote(target.path + "/api-feat-plt-1-fix/src"))"]])
  }

  @Test func restartsAnIdleAgentWithASessionInTheNewFolder() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repos: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(
        address: "t1", cwd: source.path + "/api-feat-plt-1-fix", agent: "claude-code", status: "done",
        session: "claude:s1")
    ]
    try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
      ["api-feat-plt-1-fix"], from: source, to: target)
    #expect(
      terminals.restarted == ["t1": "cd \(Shell.quote(target.path + "/api-feat-plt-1-fix")) && claude --resume='s1'"])
  }

  @Test func refusesWhileAnAgentWorksInAMovedFolder() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repos: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(
        address: "t1", cwd: source.path + "/api-feat-plt-1-fix/src", agent: "claude-code", status: "working")
    ]
    #expect(
      try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
        ["api-feat-plt-1-fix"], from: source, to: target) == nil)
    #expect(FileManager.default.fileExists(atPath: source.path + "/api-feat-plt-1-fix"))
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
