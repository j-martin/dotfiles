import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceSyncReposTests {
  private let date = Date(timeIntervalSince1970: 1_796_083_200)

  private func sync(_ workspace: Workspace, _ space: Space) throws -> Space {
    return try SpaceSync(settings: workspace.settings, report: { _ in })
      .syncLocal(space, store: SpaceStore(root: workspace.settings.root))
  }

  @Test func listsAWorktreeOneFolderDown() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repos: [])
    try FileManager.default.createDirectory(atPath: space.path + "/group", withIntermediateDirectories: true)
    try SpaceGit.addWorktree(repo: repo.path, path: space.path + "/group/api", branch: "b")
    let synced = try sync(workspace, space)
    #expect(synced.config.repos.map(\.path) == ["group/api"])
    #expect(synced.config.repos.first?.repo == Paths.abbreviate(repo.path))
  }

  @Test func listsACloneAsItsOwnCheckout() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repos: [])
    try Shell.run("git", ["clone", "--quiet", repo.path, space.path + "/api"])
    let synced = try sync(workspace, space)
    #expect(
      synced.config.repos == [SpaceRepo(path: "api", repo: Paths.abbreviate(space.path + "/api"), branch: "main")])
  }

  @Test func listsAWorktreeOfABareRepository() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/api")
    let bare = workspace.temp.path + "/src/github.com/org/web.git"
    try Shell.run("git", ["clone", "--quiet", "--bare", repo.path, bare])
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "a", date: date, repos: [])
    try Shell.run("git", ["-C", bare, "worktree", "add", "--quiet", space.path + "/web", "-b", "b"])
    let synced = try sync(workspace, space)
    #expect(synced.config.repos.map(\.path) == ["web"])
    #expect(
      SpaceGit.mainCheckout(ofWorktree: space.path + "/web").map { Paths.abbreviate($0) } == Paths.abbreviate(bare))
  }

  @Test func namesABareRepositoryWithoutItsSuffix() {
    #expect(SpaceSync.repoName(checkout: "/src/github.com/org/web.git", isClone: false) == "org/web")
  }
}
