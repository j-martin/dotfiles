import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceOrphansTests {
  let root = "/spaces"
  let kept = Space(path: "/spaces/20261205-kept", config: SpaceConfig())
  private var exists: (String) -> Bool { { $0 == "/spaces/20261205-kept" } }

  private func herdr(_ id: String, name: String, directory: String?, machine: String? = nil, _ terminals: String...)
    -> HerdrWindow.HerdrSpace
  {
    let tab = HerdrWindow.Tab(
      id: id + "-tab", name: "", terminals: terminals.map { HerdrWindow.Terminal(terminal: $0) })
    return HerdrWindow.HerdrSpace(id: id, name: name, directory: directory, machine: machine, tabs: [tab])
  }

  private func find(_ spaces: [HerdrWindow.HerdrSpace], _ terminals: [SpaceOrphans.Terminal]) -> SpaceOrphans {
    return SpaceOrphans.find(
      root: root, spaces: [kept], window: HerdrWindow(spaces: spaces), terminals: terminals, exists: exists)
  }

  @Test func findsTheFinishedTerminalsOfGoneSpaces() {
    let orphans = find(
      [],
      [
        SpaceOrphans.Terminal(address: "t1", finished: true, label: "/spaces/20261205-gone"),
        SpaceOrphans.Terminal(address: "t2", finished: true, cwd: "/spaces/20261205-gone/api"),
        SpaceOrphans.Terminal(address: "t3", finished: false, label: "/spaces/20261205-gone"),
        SpaceOrphans.Terminal(address: "t4", finished: true, label: "/spaces/20261205-kept"),
        SpaceOrphans.Terminal(address: "t5", finished: true, cwd: "/src/infra"),
      ])
    #expect(orphans.terminals == ["t1", "t2"])
  }

  @Test func findsTheHerdrSpaceOfAGoneSpace() {
    let orphans = find(
      [herdr("a", name: "gone", directory: "/spaces/20261205-gone/api", "t1")],
      [SpaceOrphans.Terminal(address: "t1", cwd: "/spaces/20261205-gone/api")])
    #expect(orphans.herdrSpaces == ["a"])
  }

  @Test func keepsTheHerdrSpaceOfARenamedSpace() {
    let orphans = find([herdr("a", name: "kept", directory: "/spaces/20261205-old-name")], [])
    #expect(orphans.herdrSpaces.isEmpty)
  }

  @Test func keepsAHerdrSpaceHoldingATerminalOfASpaceOrABusyOne() {
    let orphans = find(
      [
        herdr("a", name: "x", directory: "/spaces/20261205-gone", "t1"),
        herdr("b", name: "y", directory: "/spaces/20261205-gone", "t2"),
      ],
      [
        SpaceOrphans.Terminal(address: "t1", label: "/spaces/20261205-kept"),
        SpaceOrphans.Terminal(address: "t2", busy: true, cwd: "/spaces/20261205-gone"),
      ])
    #expect(orphans.herdrSpaces.isEmpty)
  }

  @Test func keepsOtherHerdrSpaces() {
    let orphans = find(
      [
        herdr("a", name: "catchall", directory: "/src/infra"),
        herdr("b", name: "gone", directory: "/spaces/20261205-gone", machine: "jmbp"),
      ], [])
    #expect(orphans.herdrSpaces.isEmpty)
  }

  @Test func readsTheRegisteredWorktreesOfAClone() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let worktree = workspace.temp.path + "/wt"
    try Shell.run("git", ["-C", repository.path, "worktree", "add", "--quiet", worktree, "-b", "b"])
    let registered = SpaceOrphanRemoval.registeredWorktrees(of: repository.path)
    #expect(registered.map { ($0 as NSString).lastPathComponent } == ["wt"])
  }

}
