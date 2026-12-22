import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpacePlanTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  /// A workspace with the spaces `one` (worktree of `org/api`) and `two` (worktree of `org/web`).
  /// Keeps the workspace, so its temporary directory, alive with the spaces.
  struct Fixture {
    let workspace: Workspace
    let store: SpaceStore
    let one: Space
    let two: Space
  }

  private func fixture() throws -> Fixture {
    let workspace = try Workspace()
    let api = try workspace.repository("org/api")
    let web = try workspace.repository("org/web")
    let actions = workspace.actions(ScriptedPrompter())
    let one = try actions.create(
      typed: "PLT-1 one", date: date, repositories: [RepositoryRequest(repository: api)], type: "feat")
    let two = try workspace.worktree(web, in: try actions.create(typed: "two", date: date, repositories: []))
    return Fixture(workspace: workspace, store: actions.store, one: one, two: two)
  }

  private func tab(_ id: String, _ terminals: String...) -> HerdrWindow.Tab {
    return HerdrWindow.Tab(id: id, name: id, terminals: terminals.map { HerdrWindow.Terminal(terminal: $0) })
  }

  @Test func movesNothingWhenEveryTerminalIsInItsSpace() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": one.path + "/api-PLT-1"])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.isEmpty)
  }

  @Test func movesATabWhoseTerminalsAllBelongElsewhereWhole() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1", "t2")]),
      HerdrWindow.HerdrSpace(id: "s2", name: "two", directory: two.path, tabs: []),
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": two.path + "/web", "t2": two.path])
    let moves = SpacePlan.make(layout: layout, facts: facts, store: store).moves
    #expect(moves.count == 1)
    #expect(moves.first?.whole == true)
    #expect(moves.first?.to == SpacePlan.Target(path: two.path, name: "two", herdrSpace: "s2"))
  }

  @Test func movesUnlabeledShellByItsLiveWorkingDirectoryButKeepsAgentStartDirectory() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1", "t2")]),
      HerdrWindow.HerdrSpace(id: "s2", name: "two", directory: two.path, tabs: []),
    ])
    let facts = HerdrTerminalFacts(
      cwds: ["t1": one.path, "t2": one.path],
      liveCwds: ["t1": two.path, "t2": two.path],
      programs: ["t1": "zsh", "t2": "claude"])
    let moves = SpacePlan.make(layout: layout, facts: facts, store: store).moves
    #expect(moves.count == 1)
    #expect(moves.first?.terminals == ["t1"])
    #expect(moves.first?.to.path == two.path)
  }

  @Test func movesALoneWrongTerminalOnItsOwn() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1", "t2")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": one.path, "t2": two.path])
    let moves = SpacePlan.make(layout: layout, facts: facts, store: store).moves
    #expect(moves.map(\.terminals) == [["t2"]])
    #expect(moves.first?.whole == false)
    #expect(moves.first?.to.herdrSpace == nil)
  }

  @Test func theLabelWinsOverTheDirectory() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": two.path], labels: ["t1": one.path])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.isEmpty)
  }

  @Test func aLabelOfAGoneSpaceFallsBackToTheDirectory() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": two.path], labels: ["t1": store.root + "/gone"])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.first?.to.path == two.path)
  }

  @Test func aCatchallLabelGivesWayToTheSpaceNowHoldingTheDirectory() throws {
    let fixture = try fixture()
    let store = fixture.store
    let two = fixture.two
    let catchall = store.root + "/catchall"
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "catchall", directory: "/elsewhere", tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": two.path + "/web"], labels: ["t1": catchall])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.first?.to.path == two.path)
  }

  @Test func aCatchallLabelKeepsADirectoryNoSpaceHoldsInCatchall() throws {
    let fixture = try fixture()
    let workspace = fixture.workspace
    let store = fixture.store
    let catchall = store.root + "/catchall"
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "catchall", directory: "/elsewhere", tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": workspace.temp.path], labels: ["t1": catchall])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.isEmpty)
  }

  @Test func aCatchallLabelKeepsTheHomeDirectoryItselfInCatchall() throws {
    let fixture = try fixture()
    let store = fixture.store
    let catchall = store.root + "/catchall"
    let dotfiles = store.root + "/dotfiles"
    try FileManager.default.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
    try "root: \"~\"\n".write(toFile: dotfiles + "/space.yaml", atomically: true, encoding: .utf8)
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "catchall", directory: "/elsewhere", tabs: [tab("a", "t1", "t2")])
    ])
    let facts = HerdrTerminalFacts(
      cwds: ["t1": Paths.expand("~"), "t2": Paths.expand("~/.config")],
      labels: ["t1": catchall, "t2": catchall], homeEntries: [".config"])
    let moves = SpacePlan.make(layout: layout, facts: facts, store: store).moves
    #expect(moves.map(\.terminals) == [["t2"]])
    #expect(moves.first?.to.path == dotfiles)
  }

  @Test func sendsAHomeDirectoryTheHomeRepositoryDoesNotTrackToCatchall() throws {
    let fixture = try fixture()
    let store = fixture.store
    let dotfiles = store.root + "/dotfiles"
    try FileManager.default.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
    try "root: \"~\"\n".write(toFile: dotfiles + "/space.yaml", atomically: true, encoding: .utf8)
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "dotfiles", directory: Paths.expand("~/.config"), tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": Paths.expand("~/src/github.com")], homeEntries: [".config"])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.first?.to.path == store.root + "/catchall")
  }

  @Test func keepsTheHomeDirectoryItselfInTheHomeRootSpace() throws {
    let fixture = try fixture()
    let store = fixture.store
    let dotfiles = store.root + "/dotfiles"
    try FileManager.default.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
    try "root: \"~\"\n".write(toFile: dotfiles + "/space.yaml", atomically: true, encoding: .utf8)
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "dotfiles", directory: Paths.expand("~/.config"), tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": Paths.expand("~")], homeEntries: [".config"])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.isEmpty)
  }

  @Test func sendsTerminalsNoSpaceHoldsToCatchallSuggestingASpacePerRepository() throws {
    let fixture = try fixture()
    let workspace = fixture.workspace
    let store = fixture.store
    let repository = workspace.temp.path + "/src/github.com/org/api"
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(
        id: "s1", name: "api", directory: repository, tabs: [tab("a", "t1", "t2"), tab("b", "t3")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": repository, "t2": repository + "/src", "t3": workspace.temp.path])
    let plan = SpacePlan.make(layout: layout, facts: facts, store: store)
    #expect(plan.moves.allSatisfy { $0.to.path == store.root + "/catchall" })
    #expect(plan.suggestions == [SpacePlan.Suggestion(repository: repository, terminals: ["t1", "t2"])])
  }

  @Test func sendsADirectoryOfTheHomeRepositoryToTheHomeRootSpace() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let dotfiles = store.root + "/dotfiles"
    try FileManager.default.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
    try "root: \"~\"\n".write(toFile: dotfiles + "/space.yaml", atomically: true, encoding: .utf8)
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": Paths.expand("~/.config")])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.first?.to.path == dotfiles)
  }

  @Test func leavesATerminalSeveralSpacesHold() throws {
    let fixture = try fixture()
    let workspace = fixture.workspace
    let store = fixture.store
    let notes = try workspace.temp.directory("notes")
    let actions = workspace.actions(ScriptedPrompter())
    let three = try actions.create(typed: "three", date: date, repositories: [])
    for space in [fixture.two, three] {
      _ = try workspace.temp.directory("spaces/\(space.directory)/contexts")
      try workspace.temp.link("spaces/\(space.directory)/contexts/notes", to: notes)
    }
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "notes", directory: notes, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": notes])
    let plan = SpacePlan.make(layout: layout, facts: facts, store: store)
    #expect(plan.moves.isEmpty)
    #expect(plan.ambiguous.first?.candidates.count == 2)
  }

  @Test func onlyThisMachinesSpacesCount() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, machine: "box", tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": two.path])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).moves.isEmpty)
  }

  @Test func terminalsWithoutADirectoryStay() throws {
    let fixture = try fixture()
    let store = fixture.store
    let one = fixture.one
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    #expect(SpacePlan.make(layout: layout, facts: HerdrTerminalFacts(), store: store).moves.isEmpty)
  }

  @Test func readsHerdrAppLs() throws {
    let json = """
      {"spaces": [{"id": "s1", "name": "~", "folder": "/x", "machine": null, "active": true,
        "tabs": [{"id": "t", "name": "todo", "active": true, "terminals": [{"terminal": "t1", "pane": "p", "app": null}]}]}],
       "recent": []}
      """
    let layout = try JSONDecoder().decode(HerdrWindow.self, from: Data(json.utf8))
    #expect(layout.spaces.first?.tabs.first?.terminals.map(\.terminal) == ["t1"])
  }

  @Test func listsTheHerdrSpacesStandingForNoSpaceOrADuplicate() throws {
    let fixture = try fixture()
    let one = fixture.one
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: []),
      HerdrWindow.HerdrSpace(id: "s2", name: "x", directory: one.path, tabs: []),
      HerdrWindow.HerdrSpace(id: "s3", name: "misc", directory: "/tmp", tabs: []),
      HerdrWindow.HerdrSpace(id: "s4", name: "misc", directory: "/tmp", machine: "jmbp", tabs: []),
    ])
    let plan = SpacePlan.make(layout: layout, facts: HerdrTerminalFacts(), store: fixture.store)
    #expect(plan.unmanaged == ["s2", "s3"])
  }

  @Test func movesTheTerminalsOfADuplicateHerdrSpaceToTheFirstOne() throws {
    let fixture = try fixture()
    let one = fixture.one
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")]),
      HerdrWindow.HerdrSpace(id: "s2", name: "x", directory: one.path, tabs: [tab("b", "t2")]),
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": one.path, "t2": one.path])
    let moves = SpacePlan.make(layout: layout, facts: facts, store: fixture.store).moves
    #expect(moves.map(\.terminals) == [["t2"]])
    #expect(moves.first?.to.herdrSpace == "s1")
  }
  @Test func aLabeledTerminalWhoseLiveDirectoryAnotherSpaceHoldsIsAStray() throws {
    let fixture = try fixture()
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1", "t2")]),
      HerdrWindow.HerdrSpace(id: "s2", name: "y", directory: two.path, tabs: []),
    ])
    let facts = HerdrTerminalFacts(
      cwds: ["t1": one.path, "t2": one.path], labels: ["t1": one.path, "t2": one.path],
      liveCwds: ["t1": two.path + "/web", "t2": one.path], programs: ["t1": "zsh"])
    let plan = SpacePlan.make(layout: layout, facts: facts, store: fixture.store)
    #expect(plan.moves.isEmpty)
    #expect(plan.strays.map(\.terminal) == ["t1"])
    #expect(plan.strays.first?.program == "zsh")
    #expect(plan.strays.first?.cwd == two.path + "/web")
    #expect(plan.strays.first?.label.path == one.path)
    #expect(plan.strays.first?.holder?.path == two.path)
    #expect(plan.strays.first?.holder?.herdrSpace == "s2")
  }

  @Test func aLabeledTerminalWhoseDirectoryNoSpaceHoldsIsAStrayWithoutHolder() throws {
    let fixture = try fixture()
    let one = fixture.one
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: two.path, tabs: [tab("a", "t1")])
    ])
    let facts = HerdrTerminalFacts(cwds: ["t1": "/nowhere/repository"], labels: ["t1": one.path])
    let plan = SpacePlan.make(layout: layout, facts: facts, store: fixture.store)
    #expect(plan.moves.map(\.terminals) == [["t1"]])
    #expect(plan.strays.map(\.terminal) == ["t1"])
    #expect(plan.strays.first?.holder == nil)
  }

  @Test func neitherAnUnlabeledTerminalNorACatchallLabeledOneIsAStray() throws {
    let fixture = try fixture()
    let store = fixture.store
    let two = fixture.two
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: two.path, tabs: [tab("a", "t1", "t2")])
    ])
    let facts = HerdrTerminalFacts(
      cwds: ["t1": "/nowhere", "t2": "/nowhere"], labels: ["t2": store.root + "/catchall"])
    #expect(SpacePlan.make(layout: layout, facts: facts, store: store).strays.isEmpty)
  }

  @Test func anAgentStraysByItsStartDirectoryAShellByItsLiveOne() {
    let facts = HerdrTerminalFacts(
      cwds: ["agent": "/s/one", "shell": "/s/one"], liveCwds: ["agent": "/elsewhere", "shell": "/elsewhere"],
      programs: ["agent": "claude-code", "shell": "-zsh"])
    #expect(facts.strayDirectory(of: "agent") == "/s/one")
    #expect(facts.strayDirectory(of: "shell") == "/elsewhere")
  }

  @Test func aStrayKeptInItsSpaceIsNotAskedAboutAgainUntilRelabeled() throws {
    let fixture = try fixture()
    let one = fixture.one
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: one.path, tabs: [tab("a", "t1")])
    ])
    var facts = HerdrTerminalFacts(cwds: ["t1": "/nowhere/repository"], labels: ["t1": one.path])
    facts.keptStrays = ["t1": one.path]
    #expect(SpacePlan.make(layout: layout, facts: facts, store: fixture.store).strays.isEmpty)
    facts.keptStrays = ["t1": "/s/another"]
    #expect(SpacePlan.make(layout: layout, facts: facts, store: fixture.store).strays.map(\.terminal) == ["t1"])
  }

  @Test func aTerminalLabeledWithAnArchivedSpaceIsAStrayMovedNowhere() throws {
    let fixture = try fixture()
    let two = fixture.two
    let gone = fixture.store.root + "/20261101-gone"
    let layout = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(id: "s1", name: "x", directory: "/nowhere", tabs: [tab("a", "t1")])
    ])
    var facts = HerdrTerminalFacts(cwds: ["t1": gone + "/api"], liveCwds: ["t1": two.path + "/web"])
    facts.archivedLabels = ["t1": gone]
    let plan = SpacePlan.make(layout: layout, facts: facts, store: fixture.store)
    #expect(plan.moves.isEmpty)
    #expect(plan.strays.map(\.terminal) == ["t1"])
    #expect(plan.strays.first?.labelArchived == true)
    #expect(plan.strays.first?.label.path == gone)
    #expect(plan.strays.first?.holder?.path == two.path)
    #expect(plan.strays.first?.startDirectory == gone + "/api")
  }
}
