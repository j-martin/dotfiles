import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceHerdrTests {
  private let space = Space(
    path: "/spaces/20261215-PLT-1-fix-login",
    config: SpaceConfig(repositories: [SpaceRepository(path: "api-plt-1", repository: "~/src/github.com/org/api")]))
  private let layout = HerdrWindow(spaces: [
    .init(
      id: "w1", name: "PLT-1-fix-login", directory: "/spaces/20261215-PLT-1-fix-login",
      tabs: [
        .init(
          id: "tab1", name: "api",
          terminals: [.init(terminal: "t1", app: "claude", pane: "p1"), .init(terminal: "t2", app: "zsh", pane: "p2")]),
        .init(id: "tab2", name: "root", terminals: [.init(terminal: "t3", app: "zsh", pane: "p3")]),
      ]),
    .init(id: "w2", name: "other", tabs: [.init(id: "tab3", name: "x", terminals: [.init(terminal: "t9")])]),
  ])

  @Test func theAgentsOfADirectoryAreItsTerminalsThenItsClosedSessions() {
    var withSessions = space
    let api = space.path + "/api-plt-1"
    let updated = Date(timeIntervalSince1970: 1_000)
    withSessions.config.sessions = [
      AgentSession(tool: "claude", id: "running", title: "Fix", cwd: api, updated: updated),
      AgentSession(tool: "claude", id: "closed", title: "Review", cwd: api + "/Sources", updated: updated),
      AgentSession(tool: "claude", id: "root", title: "Plan", cwd: space.path, updated: updated),
    ]
    let running = [withSessions.config.sessions[0].key: "t1"]
    let agents = SpaceCd.agents(of: [withSessions], herdr: notes(), running: running, directory: api)
    #expect(
      agents.map(\.go).compactMap { if case .focus(let member) = $0 { member.terminal.address } else { nil } } == [
        "t1", "t2",
      ])
    #expect(agents.last?.go == .resume(withSessions.config.sessions[1]))
    #expect(agents.count == 3)
    #expect(SpaceCd.label(agents[0], withSpace: false) == "→ claude (working) · tab \"api\" · api-plt-1/Sources")
    #expect(SpaceCd.label(agents[0], withSpace: true).hasPrefix("→ PLT-1-fix-login: claude (working)"))
    #expect(SpaceCd.label(agents[2], withSpace: true).hasPrefix("↻ Resume PLT-1-fix-login: claude"))
    let split = SpaceCd.agentTabs.map { tab in agents.filter(tab.keeps).count }
    #expect(SpaceCd.agentTabs.map(\.title) == ["Agents", "Panes"])
    #expect(split == [2, 1])
    #expect(!agents[1].isAgent)
    let everything = SpaceCd.agents(of: [withSessions], herdr: notes(), running: running)
    #expect(everything.count == 3 + 2)
  }

  @Test func theTabsTitlesCountTheirRows() {
    let tabs = SpaceCd.counted([
      PickerTab(title: "Spaces", items: ["a", "b"]), PickerTab(title: "Jira", items: ["PLT-1", "PLT-2", "PLT-3"]),
      PickerTab(title: "Links", items: []),
    ])
    #expect(tabs.map(\.title) == ["Spaces (2)", "Jira (3)", "Links (0)"])
  }

  @Test func withoutHerdrOrSessionsThereIsNoAgent() {
    #expect(SpaceCd.agents(of: [space], herdr: nil, running: [:]).isEmpty)
  }

  private func notes(_ extra: [SpaceHerdr.Terminal] = []) -> SpaceHerdr {
    let api = "/spaces/20261215-PLT-1-fix-login/api-plt-1"
    return SpaceHerdr(
      layout: layout,
      terminals: [
        .init(
          address: "t1",
          labels: [
            "jm.note.pane": "Waits for the review of the login fix",
            "jm.note.pane.at": "2026-12-15T10:00:00Z", "jm.note.tab": "Login work",
          ], directory: api + "/Sources", agent: "claude", status: "working"),
        .init(address: "t2", labels: [:], directory: api, agent: "zsh"),
        .init(
          address: "t3", labels: ["jm.note.space": "Ship by Friday"], directory: "/spaces/20261215-PLT-1-fix-login",
          agent: "zsh"),
        .init(address: "t9", labels: ["jm.note.space": "Not this one"]),
      ] + extra)
  }

  @Test func aSpaceShowsItsOwnNoteThenItsTabsAndPanes() {
    let blocks = notes().blocks(of: space)
    #expect(blocks.map(\.label) == ["Space", "Tab \"api\"", "Pane \"claude\" of \"api\""])
    #expect(blocks[0].note == "Ship by Friday")
    #expect(SpaceHerdr.short(blocks) == "Ship by Friday +2")
  }

  @Test func aRepositoryShowsTheNotesOfThePanesInItsDirectoryThenOfTheirTabs() {
    let blocks = notes().blocks(of: space, directory: "/spaces/20261215-PLT-1-fix-login/api-plt-1")
    #expect(blocks.map(\.label) == ["Pane \"claude\" of \"api\"", "Tab \"api\""])
    #expect(SpaceHerdr.short(blocks) == "Waits for the review … +1")
  }

  @Test func aSubAgentsNotesGoToItsParentsTab() {
    let agent = SpaceHerdr.Terminal(address: "t7", labels: ["jm.note.tab": "Sub-agent busy"], parent: "t3")
    let blocks = notes([agent]).blocks(of: space)
    #expect(blocks.contains(SpaceHerdr.Block(label: "Tab \"root\"", note: "Sub-agent busy")))
  }

  @Test func theTextSaysWhenEachNoteWasUpdated() {
    let blocks = notes().blocks(of: space, directory: "/spaces/20261215-PLT-1-fix-login/api-plt-1")
    let now = ISO8601DateFormatter().date(from: "2026-12-15T13:00:00Z")!
    #expect(
      SpaceHerdr.text(blocks, now: now)
        == "Pane \"claude\" of \"api\": Waits for the review of the login fix\nUpdated 3 h ago\n\nTab \"api\": Login work"
    )
  }

  @Test func theCdDetailsCarryTheNotes() {
    let root = SpaceCd.details(of: space, choice: 0, herdr: notes()) { _, _ in nil }
    #expect(root.contains("Notes:\nSpace: Ship by Friday"))
    let repository = SpaceCd.details(of: space, choice: 1, herdr: notes()) { _, _ in nil }
    #expect(repository.contains("Notes:\nPane \"claude\" of \"api\": Waits for the review of the login fix"))
  }

  @Test func aSpacesTerminalsAreItsTabsThenTheLabeledOnesNoTabShows() {
    let agent = SpaceHerdr.Terminal(address: "t7", labels: [:], parent: "t3", agent: "claude", status: "idle")
    let lost = SpaceHerdr.Terminal(
      address: "t8", labels: ["jm.space": "/spaces/20261215-PLT-1-fix-login"], agent: "opencode")
    let lines = notes([agent, lost]).members(of: space).map(\.line)
    #expect(
      lines == [
        "claude (working) · tab \"api\"", "zsh · tab \"api\"", "zsh · tab \"root\"",
        "claude (idle) · tab \"root\" · sub-agent", "opencode · in no pane",
      ])
  }

  @Test func theOverviewGroupsTheTerminalsByRepository() {
    let overview = SpaceCd.rootDetails(of: space, herdr: notes()) { arguments, _ in
      ["status": "## feat/x...origin/feat/x [ahead 1]\n M a.swift", "log": "3 hours ago"][arguments[0]]
    }
    #expect(
      overview.contains(
        """
        Repositories (1):
          api-plt-1  ⎇ feat/x [ahead 1] · 1 change · 3 hours ago
              ▸ claude (working) · tab "api"
              ▸ zsh · tab "api"

        Other terminals:
          ▸ zsh · tab "root"
        """))
  }
}
