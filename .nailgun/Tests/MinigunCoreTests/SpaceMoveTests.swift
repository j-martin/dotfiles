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
    let old = source.path + "/api-PLT-1"
    try FileManager.default.createDirectory(
      atPath: projects + "/" + SpaceMove.claudeProjectName(old), withIntermediateDirectories: true)
    let moved = try #require(
      try SpaceMove(actions: actions, terminals: FakeTerminals(), claudeProjects: projects).move(
        ["api-PLT-1"], from: source, to: target))
    #expect(SpaceGit.branch(at: target.path + "/api-PLT-1") == "feat/PLT-1/fix")
    #expect(!FileManager.default.fileExists(atPath: old))
    #expect(moved.config.repos.map(\.path) == ["api-PLT-1"])
    #expect(moved.config.tasks.map(\.key).contains("PLT-1"))
    #expect(actions.store.load(source.path).config.repos.isEmpty)
    #expect(
      FileManager.default.fileExists(
        atPath: projects + "/" + SpaceMove.claudeProjectName(target.path + "/api-PLT-1")))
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

  @Test func refusesWhileAnAgentWorksInAMovedFolder() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let source = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let target = try actions.create(typed: "other", date: date, repos: [])
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: source.path + "/api-PLT-1/src", agent: "claude-code", status: "working")
    ]
    #expect(
      try SpaceMove(actions: actions, terminals: terminals, claudeProjects: workspace.temp.path).move(
        ["api-PLT-1"], from: source, to: target) == nil)
    #expect(FileManager.default.fileExists(atPath: source.path + "/api-PLT-1"))
  }
}
