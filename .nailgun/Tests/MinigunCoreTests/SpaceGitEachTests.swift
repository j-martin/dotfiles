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
      SpaceRepo(path: "b", repo: "~/src/b"), SpaceRepo(path: "gone", repo: "~/src/c"),
      SpaceRepo(path: "a", repo: "~/src/a"),
    ]
    let each = SpaceGitEach(space: Space(path: temp.path + "/space", config: config))
    #expect(each.targets.map(\.name) == ["b", "a"])
  }

  @Test func theRepoHoldingAFolderIsTheOneItIsIn() throws {
    let temp = try TemporaryFolder()
    _ = try temp.folder("space/api/src")
    _ = try temp.folder("space/api-2")
    var config = SpaceConfig()
    config.repos = [SpaceRepo(path: "api", repo: "~/src/api"), SpaceRepo(path: "api-2", repo: "~/src/api")]
    let space = temp.path + "/space"
    let each = SpaceGitEach(space: Space(path: space, config: config))
    #expect(each.target(holding: space + "/api/src")?.name == "api")
    #expect(each.target(holding: space + "/api-2")?.name == "api-2")
    #expect(each.target(holding: space) == nil)
  }

  @Test func warnsWithTheCommandAndTheCount() {
    let each = SpaceGitEach(space: Space(path: "/s/20261207-thing"))
    #expect(
      each.warning(["log", "--format=%h %s"], count: 2)
        == "warning: not in a repo, running `git log '--format=%h %s'` in the 2 repos of the space thing")
  }

  @Test func thePagerLeavesItsOutputOnScreenInColor() {
    #expect(SpaceGitEach.pagerLess("-i") == "-i -F -R -X")
  }

  @Test func thePagerUsesGitsLessOptionsWhenNoneAreSet() {
    #expect(SpaceGitEach.pagerLess(nil) == "FRX")
  }

  @Test func theCommandSkipsTheGlobalOptions() {
    #expect(SpaceGitEach.command(["-c", "color.ui=always", "--no-pager", "diff", "HEAD"]) == "diff")
    #expect(SpaceGitEach.command(["--version"]) == nil)
  }

  @Test func coloredOutputForcesTheExternalDiffColorsToo() {
    #expect(SpaceGitEach.environment(color: true) == ["GIT_PAGER": "cat", "DFT_COLOR": "always"])
    #expect(SpaceGitEach.environment(color: false) == ["GIT_PAGER": "cat"])
  }
}
