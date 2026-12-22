import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceLayoutTests {
  private let spaces = [
    Space(path: "/s/20261217-a", config: SpaceConfig()), Space(path: "/s/20261217-b", config: SpaceConfig()),
  ]
  private let window = HerdrWindow(spaces: [
    .init(
      id: "sp1", name: "whatever",
      tabs: [
        .init(id: "tb1", name: "1", terminals: [.init(terminal: "t1", app: "claude-code", pane: "p1")])
      ]),
    .init(
      id: "sp2", name: "stray", tabs: [.init(id: "tb2", name: "1", terminals: [.init(terminal: "t2", pane: "p2")])]),
    .init(id: "sp3", name: "remote", machine: "box", tabs: []),
  ])

  private func terminals() throws -> [HcCoreTerminal] {
    return try JSONDecoder().decode(
      [HcCoreTerminal].self,
      from: Data(
        """
        [
        {"address":"t1","state":"live","status":{"app":"claude-code","state":"idle"},"cwd":"/s/20261217-a",
         "foreground":{"cwd":"/s/20261217-a/api","argv":["claude"]},
         "labels":{"jm.space":"/s/20261217-a","jm.note.tab":"review"}},
        {"address":"t2","state":"live"},
        {"address":"t3","state":"live","parent":"t1"},
        {"address":"t4","state":"live","labels":{"jm.space":"/s/20261217-b"}},
        {"address":"t5","state":"finished"}
        ]
        """.utf8))
  }

  @Test func matchesEachSpaceToItsHerdrSpaceWithItsPanesAndLabels() throws {
    let layout = SpaceLayout.make(spaces: spaces, window: window, terminals: try terminals())
    let herdr = try #require(layout.bySpace["/s/20261217-a"])
    #expect(herdr.id == "sp1")
    let pane = try #require(herdr.tabs.first?.panes.first)
    #expect(pane.pane == "p1")
    #expect(pane.status == "idle")
    #expect(pane.liveDirectory == "/s/20261217-a/api")
    #expect(pane.command == ["claude"])
    #expect(pane.labels == ["jm.space": "/s/20261217-a", "jm.note.tab": "review"])
    #expect(pane.children == ["t3"])
    #expect(layout.bySpace["/s/20261217-b"] == nil)
  }

  @Test func listsTheUnmanagedHerdrSpacesAndTheLiveTerminalsInNoPane() throws {
    let layout = SpaceLayout.make(spaces: spaces, window: window, terminals: try terminals())
    #expect(layout.unmanaged.map(\.id) == ["sp2", "sp3"])
    #expect(layout.paneless.map(\.terminal) == ["t4"])
    #expect(layout.paneless.first?.pane == nil)
  }
}
