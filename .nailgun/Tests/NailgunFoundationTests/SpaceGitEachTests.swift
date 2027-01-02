import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceGitEachTests {
  @Test func targetsTheRepositoriesWhoseDirectoryExistsInOrder() throws {
    let temp = try TemporaryDirectory()
    _ = try temp.directory("space/b")
    _ = try temp.directory("space/a")
    var config = SpaceConfig()
    config.repositories = [
      SpaceRepository(path: "b", repository: "~/src/b"), SpaceRepository(path: "gone", repository: "~/src/c"),
      SpaceRepository(path: "a", repository: "~/src/a"),
    ]
    let each = SpaceGitEach(space: Space(path: temp.path + "/space", config: config))
    #expect(each.targets.map(\.name) == ["b", "a"])
  }

  @Test func theRepositoryHoldingADirectoryIsTheOneItIsIn() throws {
    let temp = try TemporaryDirectory()
    _ = try temp.directory("space/api/src")
    _ = try temp.directory("space/api-2")
    var config = SpaceConfig()
    config.repositories = [
      SpaceRepository(path: "api", repository: "~/src/api"), SpaceRepository(path: "api-2", repository: "~/src/api"),
    ]
    let space = temp.path + "/space"
    let each = SpaceGitEach(space: Space(path: space, config: config))
    #expect(each.target(holding: space + "/api/src")?.name == "api")
    #expect(each.target(holding: space + "/api-2")?.name == "api-2")
    #expect(each.target(holding: space) == nil)
  }

  @Test func offersTheRepositoryHoldingAPathFirst() throws {
    let temp = try TemporaryDirectory()
    _ = try temp.directory("space/api")
    _ = try temp.directory("space/infra/tofu")
    FileManager.default.createFile(atPath: temp.path + "/space/infra/tofu/keys.tf", contents: Data())
    var config = SpaceConfig()
    config.repositories = [
      SpaceRepository(path: "api", repository: "~/src/api"), SpaceRepository(path: "infra", repository: "~/src/infra"),
    ]
    let each = SpaceGitEach(space: Space(path: temp.path + "/space", config: config))
    #expect(each.choices(["dl", "tofu/keys.tf"]).map(\.label) == ["infra", "All 2 repositories", "api"])
    #expect(each.choices(["log"]).map(\.label) == ["All 2 repositories", "api", "infra"])
    #expect(each.choices(["log"])[0].targets.map(\.name) == ["api", "infra"])
  }

  @Test func warnsWithTheCommandAndTheCount() {
    let each = SpaceGitEach(space: Space(path: "/s/20261207-thing"))
    #expect(
      each.warning(["log", "--format=%h %s"], count: 2)
        == "warning: not in a repository, running `git log '--format=%h %s'` in the 2 repositories of the space thing")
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
