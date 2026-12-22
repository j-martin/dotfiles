import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceSyncRepositoriesTests {
  private let date = Date(timeIntervalSince1970: 1_796_083_200)

  private func sync(_ workspace: Workspace, _ space: Space) throws -> Space {
    return try SpaceSync(settings: workspace.settings, report: { _ in })
      .syncLocal(space, store: SpaceStore(root: workspace.settings.root))
  }

  @Test func listsAWorktreeOneDirectoryDown() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repositories: [])
    try FileManager.default.createDirectory(atPath: space.path + "/group", withIntermediateDirectories: true)
    try SpaceGit.addWorktree(repository: repository.path, path: space.path + "/group/api", branch: "b")
    let synced = try sync(workspace, space)
    #expect(synced.config.repositories.map(\.path) == ["group/api"])
    #expect(synced.config.repositories.first?.repository == Paths.abbreviate(repository.path))
  }

  @Test func listsACloneAsItsOwnCheckout() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repositories: [])
    try Shell.run("git", ["clone", "--quiet", repository.path, space.path + "/api"])
    let synced = try sync(workspace, space)
    #expect(
      synced.config.repositories == [
        SpaceRepository(path: "api", repository: Paths.abbreviate(space.path + "/api"), branch: "main")
      ])
  }

  @Test func warnsAboutACloneHoldingTheOnlyCopyOfItsWork() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repositories: [])
    let clone = space.path + "/api"
    try Shell.run("git", ["clone", "--quiet", repository.path, clone])
    #expect(SpaceSync.unsavedClones(of: try sync(workspace, space)).isEmpty)
    try "x".write(toFile: clone + "/new.txt", atomically: true, encoding: .utf8)
    #expect(SpaceGit.unsavedWork(ofClone: clone) == "uncommitted changes")
    try SpaceGit.git(["add", "new.txt"], in: clone)
    try SpaceGit.git(
      ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "commit", "--quiet", "-m", "x"],
      in: clone)
    #expect(SpaceGit.unsavedWork(ofClone: clone) == "1 commit on no remote")
    try SpaceGit.git(["remote", "remove", "origin"], in: clone)
    let warnings = SpaceSync.unsavedClones(of: try sync(workspace, space))
    #expect(warnings.count == 1)
    #expect(warnings.first?.hasPrefix(space.directory + "/api is the only copy of its work (no remote)") == true)
  }

  @Test func doesNotWarnAboutAWorktree() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repositories: [])
    try SpaceGit.addWorktree(repository: repository.path, path: space.path + "/api", branch: "b")
    try "x".write(toFile: space.path + "/api/new.txt", atomically: true, encoding: .utf8)
    #expect(SpaceSync.unsavedClones(of: try sync(workspace, space)).isEmpty)
  }

  @Test func listsAWorktreeOfABareRepository() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let bare = workspace.temp.path + "/src/github.com/org/web.git"
    try Shell.run("git", ["clone", "--quiet", "--bare", repository.path, bare])
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repositories: [])
    try Shell.run("git", ["-C", bare, "worktree", "add", "--quiet", space.path + "/web", "-b", "b"])
    let synced = try sync(workspace, space)
    #expect(synced.config.repositories.map(\.path) == ["web"])
    #expect(
      SpaceGit.mainCheckout(ofWorktree: space.path + "/web").map { Paths.abbreviate($0) } == Paths.abbreviate(bare))
  }

  @Test func namesABareRepositoryWithoutItsSuffix() {
    #expect(SpaceSync.repositoryName(checkout: "/src/github.com/org/web.git", isClone: false) == "org/web")
  }
}
