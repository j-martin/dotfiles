import Foundation
import MinigunCore
import Testing

@testable import NailgunCore

struct HerdrSpaceFinderTests {
  private let spaceA = Space(path: "/spaces/20261205-a")
  private let spaceB = Space(path: "/spaces/20261205-b")

  @Test func herdrSpaceIsTheLocalOneOnTheFolderElseNamedAfterTheSpace() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(id: "remote", machine: "box", folder: "/spaces/20261205-a"),
      HerdrSpace(id: "named", name: "a"),
      HerdrSpace(id: "opened", folder: "/spaces/20261205-a"),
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
      HerdrSpace(id: "a", folder: "/spaces/20261205-a"),
      HerdrSpace(id: "b", folder: "/spaces/20261205-b", active: true),
    ])
    #expect(HerdrSpaceFinder.pick(matches, layout: layout) { [$0.path] }?.herdr?.id == "b")
    #expect(HerdrSpaceFinder.pick(matches, layout: nil) { [$0.path] }?.space == spaceA)
  }

  @Test func referencePathGoesThroughTheSpaceFromItsFolder() {
    let match = HerdrSpaceMatch(
      space: spaceA, path: "/spaces/20261205-a/infra/x.go", folders: ["/spaces/20261205-a", "/src/infra"], herdr: nil)
    #expect(match.referencePath("/src/infra/x.go", cwd: "/spaces/20261205-a") == "/spaces/20261205-a/infra/x.go")
    #expect(match.referencePath("/src/infra/x.go", cwd: "/src/infra") == "/src/infra/x.go")
    #expect(match.holds("/src/infra/pkg"))
    #expect(!match.holds("/src/web"))
  }
}
