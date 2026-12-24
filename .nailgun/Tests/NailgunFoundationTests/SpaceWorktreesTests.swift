import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceWorktreesTests {
  private func space(_ workspace: Workspace) throws -> (SpaceActions, Space, LocalRepository) {
    let infra = try workspace.repository("org/infra")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(
      typed: "PLT-1 fix login", date: Date(), repositories: [RepositoryRequest(repository: infra)], type: "fix")
    return (actions, space, infra)
  }

  private func commit(in directory: String) throws {
    try Shell.run(
      "git",
      ["-C", directory, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "--allow-empty", "-m", "x"])
  }

  @Test func startsANewWorktreeFromTheHighlightedBranch() throws {
    let workspace = try Workspace()
    let (actions, space, infra) = try space(workspace)
    let worktree = try #require(space.config.repositories.first)
    try commit(in: space.path + "/" + worktree.path)
    let tip = try SpaceGit.git(["rev-parse", "fix/PLT-1/fix-login"], in: infra.path)
    let worktrees = SpaceWorktrees(actions: actions)
    let changed = try worktrees.add("fix/PLT-1/other", from: .branch("fix/PLT-1/fix-login"), of: worktree, in: space)
    #expect(changed.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login", "fix/PLT-1/other"])
    #expect(try SpaceGit.git(["rev-parse", "fix/PLT-1/other"], in: infra.path) == tip)
  }

  @Test func startsANewWorktreeFromOriginHeadWhenAsked() throws {
    let workspace = try Workspace()
    let (actions, space, infra) = try space(workspace)
    let worktree = try #require(space.config.repositories.first)
    try commit(in: space.path + "/" + worktree.path)
    let main = try SpaceGit.git(["rev-parse", "main"], in: infra.path)
    let changed = try SpaceWorktrees(actions: actions).add("fix/other", from: .originHead, of: worktree, in: space)
    #expect(changed.config.repositories.count == 2)
    #expect(try SpaceGit.git(["rev-parse", "fix/other"], in: infra.path) == main)
  }

  @Test func refusesAnExistingBranch() throws {
    let workspace = try Workspace()
    let (actions, space, _) = try space(workspace)
    let worktree = try #require(space.config.repositories.first)
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceWorktrees(actions: actions).add("main", from: .originHead, of: worktree, in: space)
    }
  }

  @Test func removesAWorktreeKeepingItsBranch() throws {
    let workspace = try Workspace()
    let (actions, space, infra) = try space(workspace)
    let worktree = try #require(space.config.repositories.first)
    let changed = try SpaceWorktrees(actions: actions).remove(worktree, in: space, force: false)
    #expect(changed.config.repositories.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: space.path + "/" + worktree.path))
    #expect(SpaceGit.hasBranch("fix/PLT-1/fix-login", in: infra.path))
  }

  @Test func labelsAWorktreeWithItsRepositoryAndBranch() throws {
    let workspace = try Workspace()
    let (_, space, _) = try space(workspace)
    let worktree = try #require(space.config.repositories.first)
    #expect(SpaceCd.worktreeLabel(worktree, in: space) == "infra  ⎇ fix/PLT-1/fix-login")
  }
}
