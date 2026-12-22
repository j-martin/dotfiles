import Foundation
import NailgunFoundation
import Testing

@testable import NailgunCore

struct HerdrSpaceFinderTests {
  private let spaceA = Space(path: "/spaces/20261205-a")
  private let spaceB = Space(path: "/spaces/20261205-b")

  @Test func herdrSpaceIsTheLocalOneOnTheDirectoryElseNamedAfterTheSpace() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(id: "remote", machine: "box", directory: "/spaces/20261205-a"),
      HerdrSpace(id: "named", name: "a"),
      HerdrSpace(id: "opened", directory: "/spaces/20261205-a"),
    ])
    #expect(HerdrSpaceFinder.herdrSpace(of: spaceA, in: layout)?.id == "opened")
    #expect(HerdrSpaceFinder.herdrSpace(of: spaceA, in: HerdrLayout(spaces: [layout.spaces[1]]))?.id == "named")
    #expect(HerdrSpaceFinder.herdrSpace(of: spaceB, in: layout) == nil)
  }

  @Test func pickPrefersTheSpaceShownInHerdr() {
    let matches = [
      SpaceStore.Match(space: spaceA, path: "/spaces/20261205-a/infra/x.go"),
      SpaceStore.Match(space: spaceB, path: "/spaces/20261205-b/infra/x.go"),
    ]
    let layout = HerdrLayout(spaces: [
      HerdrSpace(id: "a", directory: "/spaces/20261205-a"),
      HerdrSpace(id: "b", directory: "/spaces/20261205-b", active: true),
    ])
    #expect(HerdrSpaceFinder.pick(matches, layout: layout) { [$0.path] }?.herdr?.id == "b")
    #expect(HerdrSpaceFinder.pick(matches, layout: nil) { [$0.path] }?.space == spaceA)
  }

  @Test func referencePathGoesThroughTheSpaceFromItsDirectory() {
    let match = HerdrSpaceMatch(
      space: spaceA, path: "/spaces/20261205-a/infra/x.go", directories: ["/spaces/20261205-a", "/src/infra"],
      herdr: nil)
    #expect(match.referencePath("/src/infra/x.go", cwd: "/spaces/20261205-a") == "/spaces/20261205-a/infra/x.go")
    #expect(match.referencePath("/src/infra/x.go", cwd: "/src/infra") == "/src/infra/x.go")
    #expect(match.holds("/src/infra/pkg"))
    #expect(!match.holds("/src/web"))
  }

  @Test func infersSpaceAndRepositoryFromPRURL() {
    var config = SpaceConfig()
    config.repositories = [
      SpaceRepository(path: "api-12", repository: "org/api", branch: "feat/plt-1/fix"),
      SpaceRepository(path: "web-12", repository: "org/web", branch: "feat/plt-1/ui"),
    ]
    config.prs = [SpacePullRequest(url: "https://github.com/org/api/pull/42", branch: "feat/plt-1/fix")]
    let space = Space(path: "/spaces/20261218-plt-1-fix", config: config)
    let found = HerdrSpaceFinder.infer(
      url: "https://github.com/org/api/pull/42/files", spaces: [spaceA, space], layout: nil)
    #expect(found?.space.path == space.path)
    #expect(found?.path == "/spaces/20261218-plt-1-fix/api-12")
  }

  @Test func infersSpaceFromJiraURLOrTitleAndContextURL() {
    var config = SpaceConfig()
    config.tasks = [SpaceTask(key: "PLT-99")]
    config.origin = "https://acme.slack.com/archives/C1/p1700000000000100"
    config.contexts = [SpaceContext(url: "https://docs.example.com/spec/1")]
    let space = Space(path: "/spaces/20261218-plt-99-auth", config: config)

    #expect(
      HerdrSpaceFinder.infer(url: "https://acme.atlassian.net/browse/PLT-99", spaces: [spaceA, space], layout: nil)?
        .space.path == space.path)
    #expect(
      HerdrSpaceFinder.infer(
        url: "https://acme.slack.com/archives/C1/p1700000000000100?thread_ts=1", spaces: [spaceA, space], layout: nil)?
        .space.path == space.path)
    #expect(
      HerdrSpaceFinder.infer(url: "https://docs.example.com/spec/1/#top", spaces: [spaceA, space], layout: nil)?.space
        .path == space.path)
    #expect(
      HerdrSpaceFinder.infer(url: nil, title: "[PLT-99] Fix auth - Brave", spaces: [spaceA, space], layout: nil)?.space
        .path == space.path)
  }

  @Test func infersSpaceFromGitHubRepositoryURLPreferringActiveHerdrSpace() {
    var config = SpaceConfig()
    config.repositories = [SpaceRepository(path: "api", repository: "~/src/github.com/org/api")]
    let first = Space(path: "/spaces/20261210-old", config: config)
    let second = Space(path: "/spaces/20261218-active", config: config)
    let layout = HerdrLayout(spaces: [HerdrSpace(id: "s2", directory: second.path, active: true)])
    let found = HerdrSpaceFinder.infer(
      url: "https://github.com/org/api/issues/7", spaces: [first, second], layout: layout)
    #expect(found?.space.path == second.path)
    #expect(found?.path == "/spaces/20261218-active/api")
  }
}
