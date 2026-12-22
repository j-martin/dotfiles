import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct HerdrWindowTests {
  let space = Space(path: "/spaces/20261205-PLT-1-fix", config: SpaceConfig())

  private func herdr(
    _ id: String, name: String = "", directory: String? = nil, machine: String? = nil, _ terminals: String...
  )
    -> HerdrWindow.HerdrSpace
  {
    let tab = HerdrWindow.Tab(
      id: id + "-tab", name: "", terminals: terminals.map { HerdrWindow.Terminal(terminal: $0) })
    return HerdrWindow.HerdrSpace(id: id, name: name, directory: directory, machine: machine, tabs: [tab])
  }

  @Test func findsTheSpaceHoldingALabeledTerminal() {
    let window = HerdrWindow(spaces: [herdr("a", name: "PLT-1-fix", "t1"), herdr("b", directory: "/elsewhere", "t2")])
    #expect(window.space(of: space, labeled: ["t2"])?.id == "b")
  }

  @Test func aTerminalBelongsToTheSpaceItIsLabeledWithElseTheOneShowingIt() {
    let other = Space(path: "/spaces/20261206-PLT-2-other", config: SpaceConfig())
    let catchall = Space(path: "/spaces/catchall", config: SpaceConfig())
    let window = HerdrWindow(spaces: [
      herdr("a", name: "PLT-1-fix", "t1"), herdr("b", name: "catchall", "t2"), herdr("c", name: "unknown", "t3"),
    ])
    let spaces = [space, other, catchall]
    #expect(window.space(ofTerminal: "t1", label: nil, among: spaces) == space)
    #expect(window.space(ofTerminal: "t1", label: other.path, among: spaces) == other)
    #expect(window.space(ofTerminal: "t2", label: nil, among: spaces) == nil)
    #expect(window.space(ofTerminal: "t3", label: nil, among: spaces) == nil)
    #expect(window.space(ofTerminal: "t9", label: nil, among: spaces) == nil)
  }

  @Test func findsTheSpaceMadeInADirectoryUnderIt() {
    let window = HerdrWindow(spaces: [herdr("a", name: "PLT-1-fix"), herdr("b", directory: space.path + "/api")])
    #expect(window.space(of: space, labeled: [])?.id == "b")
  }

  @Test func findsTheSpaceNamedAfterIt() {
    let window = HerdrWindow(spaces: [herdr("a", directory: "/old"), herdr("b", name: "PLT-1-fix", directory: "/old")])
    #expect(window.space(of: space, labeled: [])?.id == "b")
  }

  @Test func findsItsShellInADirectoryBeforeAnAgent() {
    let tab = HerdrWindow.Tab(
      id: "tab", name: "",
      terminals: [
        HerdrWindow.Terminal(terminal: "root"), HerdrWindow.Terminal(terminal: "agent", app: "claude"),
        HerdrWindow.Terminal(terminal: "shell"),
      ])
    let shown = HerdrWindow.HerdrSpace(id: "a", name: "PLT-1-fix", tabs: [tab])
    let directories = [
      "root": [space.path], "agent": [space.path + "/api"], "shell": [space.path + "/api/cmd", space.path],
    ]
    #expect(shown.terminal(in: space.path + "/api", directories: directories) == "shell")
  }

  @Test func findsNoTerminalOutsideTheDirectory() {
    let shown = herdr("a", name: "PLT-1-fix", "t1")
    #expect(shown.terminal(in: space.path + "/api", directories: ["t1": [space.path + "/api-2"]]) == nil)
  }

  @Test func skipsTheSpacesOfOtherMachines() {
    let window = HerdrWindow(spaces: [herdr("a", name: "PLT-1-fix", directory: space.path, machine: "jmbp")])
    #expect(window.space(of: space, labeled: []) == nil)
  }

  @Test func adoptsIntoTheSpaceOfTheOtherLabeledTerminals() {
    let window = HerdrWindow(spaces: [herdr("a", "moving"), herdr("b", "staying")])
    let found = SpaceAdopt.target(in: window, of: space, labeled: ["moving", "staying"], moving: ["moving"])
    #expect(found?.id == "b")
  }

  @Test func opensASpaceWhenOnlyTheMovingTerminalsAreLabeled() {
    let window = HerdrWindow(spaces: [herdr("a", "moving")])
    #expect(SpaceAdopt.target(in: window, of: space, labeled: ["moving"], moving: ["moving"]) == nil)
  }

  @Test func findsTheTabShowingATerminal() {
    let window = HerdrWindow(spaces: [herdr("a", "t1"), herdr("b", "t2")])
    #expect(window.place(of: "t2").map { [$0.space, $0.tab] } == ["b", "b-tab"])
  }

  @Test func opensTheSpacesWithoutAHerdrSpace() {
    let other = Space(path: "/spaces/20261205-infra", config: SpaceConfig())
    let window = HerdrWindow(spaces: [herdr("a", "t1")])
    #expect(SpaceArrange.missing([space, other], in: window, labels: ["t1": space.path]).map(\.path) == [other.path])
  }

  @Test func closesOnlyTheEmptiedSourceSpaces() {
    let empty = HerdrWindow.HerdrSpace(id: "b", name: "", tabs: [HerdrWindow.Tab(id: "b-tab", name: "", terminals: [])])
    let untouched = HerdrWindow.HerdrSpace(id: "c", name: "", tabs: [])
    let window = HerdrWindow(spaces: [herdr("a", "t1"), empty, untouched])
    #expect(SpaceArrange.emptied(["a", "b"], in: window) == ["b"])
  }

  @Test func marksAnUnmanagedHerdrSpaceOnce() {
    let marked = SpaceArrange.marked("misc", unmanaged: true)
    #expect([marked, SpaceArrange.marked(marked, unmanaged: true)] == ["⚠️ misc", "⚠️ misc"])
  }

  @Test func unmarksAHerdrSpaceManagedAgain() {
    #expect(SpaceArrange.marked("⚠️ PLT-1-fix", unmanaged: false) == "PLT-1-fix")
  }

  @Test func ordersTheHerdrSpacesLatestActivityFirst() {
    let older = Space(path: "/spaces/20261201-old", config: SpaceConfig())
    let dotfiles = Space(path: "/spaces/dotfiles", config: SpaceConfig())
    let window = HerdrWindow(spaces: [
      herdr("misc"), herdr("d", directory: dotfiles.path), herdr("o", directory: older.path),
      herdr("p", directory: space.path),
      herdr("remote", directory: older.path, machine: "box"),
    ])
    let activity: [String: Date] = [
      older.path: Date(timeIntervalSince1970: 200), space.path: Date(timeIntervalSince1970: 100),
    ]
    #expect(
      SpaceArrange.order([dotfiles, space, older], in: window, labels: [:], activity: { activity[$0.path] })
        == ["o", "p", "d", "misc"])
  }

  @Test func movesEachHerdrSpaceToItsPlace() {
    let moves = SpaceArrange.moves(from: ["a", "b", "c", "d"], to: ["c", "a", "b", "d"])
    #expect(moves.map(\.id) == ["c"])
    #expect(moves.map(\.index) == [1])
  }

  @Test func movesNothingInOrder() {
    #expect(SpaceArrange.moves(from: ["a", "b"], to: ["a", "b"]).isEmpty)
  }

  @Test func renamesAHerdrSpaceAfterItsSpace() {
    let window = HerdrWindow(spaces: [herdr("a", name: "PLT-1", "t1")])
    #expect(
      SpaceArrange.renames([space], in: window, labels: ["t1": space.path])
        == [SpaceArrange.Rename(id: "a", from: "PLT-1", to: "PLT-1-fix")])
  }

  @Test func leavesAHerdrSpaceNamedAfterItsSpace() {
    let window = HerdrWindow(spaces: [herdr("a", name: "PLT-1-fix", directory: space.path)])
    #expect(SpaceArrange.renames([space], in: window, labels: [:]).isEmpty)
  }

  @Test func renamesAHerdrSpaceStandingForSeveralSpacesOnce() {
    let nested = Space(path: space.path + "/inner", config: SpaceConfig())
    let window = HerdrWindow(spaces: [herdr("a", name: "old", directory: space.path + "/inner")])
    #expect(SpaceArrange.renames([space, nested], in: window, labels: [:]).map(\.to) == ["PLT-1-fix"])
  }

  @Test func titlesTheTabOfItsOnlyAgentBesideShells() {
    let window = HerdrWindow(spaces: [
      .init(
        id: "s1", name: "a",
        tabs: [
          .init(
            id: "tb1", name: "1",
            terminals: [.init(terminal: "t1", app: "claude-code", pane: "p1"), .init(terminal: "t2", pane: "p2")])
        ])
    ])
    #expect(window.titling("t1", as: "PLT-1 fix")?.command == "tab.rename")
    #expect(window.titling("t1", as: "PLT-1 fix")?.arguments == ["id": "tb1", "name": "PLT-1 fix"])
  }

  @Test func tabTerminalsAreEveryTerminalOfTheTabShowingIt() {
    let window = HerdrWindow(spaces: [
      .init(
        id: "s1", name: "a",
        tabs: [
          .init(id: "tb1", name: "1", terminals: [.init(terminal: "t1", pane: "p1")]),
          .init(
            id: "tb2", name: "2", terminals: [.init(terminal: "t2", pane: "p2"), .init(terminal: "t3", pane: "p3")]),
        ])
    ])
    #expect(window.tabTerminals(of: "t3") == ["t2", "t3"])
    #expect(window.tabTerminals(of: "t9") == ["t9"])
  }

  @Test func spaceTerminalsAreEveryTerminalOfTheSpaceShowingIt() {
    let window = HerdrWindow(spaces: [
      .init(
        id: "s1", name: "a",
        tabs: [
          .init(id: "tb1", name: "1", terminals: [.init(terminal: "t1", pane: "p1")]),
          .init(id: "tb2", name: "2", terminals: [.init(terminal: "t2", pane: "p2")]),
        ]),
      .init(id: "s2", name: "b", tabs: [.init(id: "tb3", name: "1", terminals: [.init(terminal: "t3", pane: "p3")])]),
    ])
    #expect(window.spaceTerminals(of: "t2") == ["t1", "t2"])
    #expect(window.spaceTerminals(of: "t9") == ["t9"])
  }

  @Test func shownTerminalIsTheNearestAncestorATabShows() {
    let window = HerdrWindow(spaces: [
      .init(id: "s1", name: "a", tabs: [.init(id: "tb1", name: "1", terminals: [.init(terminal: "t1", pane: "p1")])])
    ])
    #expect(window.shownTerminal(of: "t1", parents: [:]) == "t1")
    #expect(window.shownTerminal(of: "t3", parents: ["t3": "t2", "t2": "t1"]) == "t1")
    #expect(window.shownTerminal(of: "t3", parents: ["t3": "t2", "t2": "t3"]) == nil)
  }

  @Test func titlesThePaneOfAnAgentSharingItsTabWithAnother() {
    let window = HerdrWindow(spaces: [
      .init(
        id: "s1", name: "a",
        tabs: [
          .init(
            id: "tb1", name: "1",
            terminals: [
              .init(terminal: "t1", app: "claude-code", pane: "p1"),
              .init(terminal: "t2", app: "claude-code", pane: "p2"),
            ])
        ])
    ])
    #expect(window.titling("t2", as: "x")?.arguments == ["pane": "p2", "name": "x"])
  }

  @Test func titlesNothingForATerminalOfAnotherMachine() {
    let window = HerdrWindow(spaces: [
      .init(
        id: "s1", name: "a", machine: "vps", tabs: [.init(id: "tb1", name: "1", terminals: [.init(terminal: "t1")])])
    ])
    #expect(window.titling("t1", as: "x") == nil)
  }

  @Test func tiRunsTitle() {
    #expect(SpaceCLI.commandTree.expand(["ag", "ti", "x"]) == ["agents", "title", "x"])
  }
}
