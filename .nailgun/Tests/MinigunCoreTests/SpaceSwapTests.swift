import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceSwapTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  /// Returns a space symlinking `org/api` as `api`, its checkout on `feat/PLT-1/fix`, as spaces did before they only
  /// held worktrees.
  private func linked(_ workspace: Workspace, _ actions: SpaceActions) throws -> (LocalRepo, Space) {
    let repo = try workspace.repo("org/api")
    try SpaceGit.git(["checkout", "--quiet", "-b", "feat/PLT-1/fix"], in: repo.path)
    let space = try workspace.link(repo, in: try actions.create(typed: "PLT-1 fix", date: date, repos: []))
    return (repo, space)
  }

  @Test func turnsASymlinkIntoAWorktreePuttingTheCheckoutBack() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let (repo, space) = try linked(workspace, actions)
    try "y".write(toFile: repo.path + "/wip.txt", atomically: true, encoding: .utf8)
    let swapped = try #require(try SpaceSwap(actions: actions).swap(space, path: "api"))
    #expect(SpaceGit.branch(at: space.path + "/api") == "feat/PLT-1/fix")
    #expect(SpaceGit.branch(at: repo.path) == "main")
    #expect(FileManager.default.fileExists(atPath: space.path + "/api/wip.txt"))
    #expect(swapped.config.repos.map(\.kind) == [.worktree])
  }

  @Test func sendsItsShellsBackInAndRestartsItsIdleAgents() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let (_, space) = try linked(workspace, actions)
    let folder = space.path + "/api"
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: folder + "/src"),
      SpaceTerminal(address: "t2", cwd: folder, agent: "claude-code", status: "done", session: "claude:s1"),
      SpaceTerminal(address: "t3", cwd: space.path),
    ]
    try SpaceSwap(actions: actions, terminals: terminals).swap(space, path: "api")
    #expect(terminals.sent == ["t1": ["cd \(Shell.quote(folder + "/src"))"]])
    #expect(terminals.restarted == ["t2": "cd \(Shell.quote(folder)) && claude --resume='s1'"])
  }

  @Test func refusesACheckoutOnItsDefaultBranch() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try workspace.link(repo, in: try actions.create(typed: "thing", date: date, repos: []))
    #expect(throws: SpaceStore.Failure.self) { try SpaceSwap(actions: actions).swap(space, path: "api") }
  }

  @Test func refusesAWorktree() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceSwap(actions: actions).swap(space, path: "api-feat-plt-1-fix")
    }
  }
}
