import Foundation
import NailgunFoundation
import Testing

@testable import NailgunCore

struct HerdrAgentSpaceTests {
  private let spaceA = Space(path: "/spaces/20261205-a")
  private let catchall = Space(path: "/spaces/catchall")

  private func which(_ path: String) -> [SpaceStore.Match] {
    return path.hasPrefix(spaceA.path) ? [SpaceStore.Match(space: spaceA, path: path)] : []
  }

  @Test func labelWins() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: "/spaces/catchall", cwd: "/spaces/20261205-a", spaces: [spaceA, catchall], layout: nil,
      which: which)
    #expect(space == catchall)
  }

  @Test func theHerdrSpaceHoldingTheTerminalComesNext() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(
        id: "c", name: "catchall", directory: "/spaces/catchall",
        tabs: [HerdrTab(terminals: [HerdrTerminal(terminal: "t1")])])
    ])
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/spaces/20261205-a", spaces: [spaceA, catchall], layout: layout, which: which)
    #expect(space == catchall)
  }

  @Test func theDirectoryComesLast() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/spaces/20261205-a/infra", spaces: [spaceA, catchall], layout: nil,
      which: which)
    #expect(space == spaceA)
  }

  @Test func noSpaceWithoutAnyClue() {
    let space = HerdrSpaceFinder.agentSpace(
      terminal: "t1", label: nil, cwd: "/elsewhere", spaces: [spaceA, catchall], layout: nil, which: which)
    #expect(space == nil)
  }
}
