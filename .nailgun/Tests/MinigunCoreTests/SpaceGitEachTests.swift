import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceGitEachTests {
  @Test func targetsTheReposWhoseFolderExistsInOrder() throws {
    let temp = try TemporaryFolder()
    _ = try temp.folder("space/b")
    _ = try temp.folder("space/a")
    var config = SpaceConfig()
    config.repos = [
      SpaceRepo(path: "b", repo: "~/src/b", kind: .worktree), SpaceRepo(path: "gone", repo: "~/src/c", kind: .symlink),
      SpaceRepo(path: "a", repo: "~/src/a", kind: .symlink),
    ]
    let each = SpaceGitEach(space: Space(path: temp.path + "/space", config: config))
    #expect(each.targets.map(\.name) == ["b", "a"])
  }

  @Test func warnsWithTheCommandAndTheCount() {
    let each = SpaceGitEach(space: Space(path: "/s/20261207-thing"))
    #expect(
      each.warning(["log", "--format=%h %s"], count: 2)
        == "warning: not in a repo, running `git log '--format=%h %s'` in the 2 repos of the space thing")
  }
}
