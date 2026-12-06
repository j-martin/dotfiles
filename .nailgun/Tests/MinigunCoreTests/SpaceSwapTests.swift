import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceSwapTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func turnsAWorktreeIntoASymlinkOnItsBranchCarryingTheChanges() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    try "x".write(toFile: space.path + "/api-feat-plt-1-fix/new.txt", atomically: true, encoding: .utf8)
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let swapped = try #require(
      try SpaceSwap(actions: workspace.actions(prompter)).swap(space, path: "api-feat-plt-1-fix"))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: space.path + "/api-feat-plt-1-fix") == repo.path)
    #expect(SpaceGit.branch(at: repo.path) == "feat/PLT-1/fix")
    #expect(FileManager.default.fileExists(atPath: repo.path + "/new.txt"))
    #expect(swapped.config.repos.map(\.kind) == [.symlink])
  }

  @Test func sendsItsShellsBackInAndRestartsItsIdleAgents() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    let folder = space.path + "/api-feat-plt-1-fix"
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: folder + "/src"),
      SpaceTerminal(address: "t2", cwd: folder, agent: "claude-code", status: "done", session: "claude:s1"),
      SpaceTerminal(address: "t3", cwd: space.path),
    ]
    try SpaceSwap(actions: workspace.actions(ScriptedPrompter()), terminals: terminals).swap(
      space, path: "api-feat-plt-1-fix")
    #expect(terminals.sent == ["t1": ["cd \(Shell.quote(folder + "/src"))"]])
    #expect(terminals.restarted == ["t2": "cd \(Shell.quote(folder)) && claude --resume='s1'"])
  }

  @Test func turnsASymlinkIntoAWorktreePuttingTheCheckoutBack() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    _ = try SpaceSwap(actions: actions).swap(space, path: "api-feat-plt-1-fix")
    try "y".write(toFile: repo.path + "/wip.txt", atomically: true, encoding: .utf8)
    let back = try #require(
      try SpaceSwap(actions: actions).swap(actions.store.load(space.path), path: "api-feat-plt-1-fix"))
    #expect(SpaceGit.branch(at: space.path + "/api-feat-plt-1-fix") == "feat/PLT-1/fix")
    #expect(SpaceGit.branch(at: repo.path) == "main")
    #expect(FileManager.default.fileExists(atPath: space.path + "/api-feat-plt-1-fix/wip.txt"))
    #expect(back.config.repos.map(\.kind) == [.worktree])
  }

  @Test func refusesACheckoutOnItsDefaultBranch() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(
      typed: "thing", date: date, repos: [RepoRequest(repo: repo, kind: .symlink)])
    #expect(throws: SpaceStore.Failure.self) { try SpaceSwap(actions: actions).swap(space, path: "api") }
  }

  @Test func asksAboutAnotherSpaceLinkingTheCheckout() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix", date: date, repos: [RepoRequest(repo: repo)], type: "feat")
    _ = try actions.create(typed: "other", date: date, repos: [RepoRequest(repo: repo, kind: .symlink)])
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    #expect(try SpaceSwap(actions: workspace.actions(prompter)).swap(space, path: "api-feat-plt-1-fix") == nil)
    #expect(prompter.asked.first?.contains("symlinks") == true)
    #expect(SpaceGit.branch(at: space.path + "/api-feat-plt-1-fix") == "feat/PLT-1/fix")
  }
}
