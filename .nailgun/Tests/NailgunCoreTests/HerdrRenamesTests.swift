import Foundation
import NailgunFoundation
import Testing

@testable import NailgunCore

@Suite struct HerdrRenamesTests {
  private let space = Space(path: "/s/20261205-login", config: SpaceConfig())

  private func layout(_ name: String, machine: String? = nil) -> HerdrLayout {
    return HerdrLayout(spaces: [HerdrSpace(id: "w1", name: name, machine: machine, directory: space.path)])
  }

  @Test func reportsAHerdrRenameOnlyAfterTheFirstCheck() {
    var renames = HerdrRenames()
    let find = { (directory: String) in directory == space.path ? space : nil }
    #expect(renames.renamed(in: layout("old"), space: find).isEmpty)
    #expect(renames.renamed(in: layout("new"), space: find).map(\.name) == ["new"])
    #expect(renames.renamed(in: layout("new"), space: find).isEmpty)
  }

  @Test func ignoresARenameToTheSpaceNameAndMachines() {
    var renames = HerdrRenames()
    let find = { (_: String) in space }
    _ = renames.renamed(in: layout("old"), space: find)
    #expect(renames.renamed(in: layout("login"), space: find).isEmpty)
    var remote = HerdrRenames()
    _ = remote.renamed(in: layout("a", machine: "box"), space: find)
    #expect(remote.renamed(in: layout("b", machine: "box"), space: find).isEmpty)
  }
}
