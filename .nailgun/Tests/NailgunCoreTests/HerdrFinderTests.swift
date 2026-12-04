import CoreGraphics
import Foundation
import Testing

@testable import NailgunCore

private let patterns = ["claude", "copilot"]

private func term(_ terminal: String, _ app: String? = nil, pane: String? = nil, status: String? = nil)
  -> HerdrTerminal
{
  return HerdrTerminal(terminal: terminal, pane: pane, app: app, status: status)
}

private func layout(_ spaces: [[HerdrTerminal]]) -> HerdrLayout {
  return HerdrLayout(spaces: spaces.map { HerdrSpace(tabs: [HerdrTab(terminals: $0)]) })
}

@Suite struct HerdrFinderTests {
  @Test func ageUsesTheLargestUnit() {
    let now = 10_000_000_000
    #expect(
      [45, 12 * 60, 3 * 3600 + 59 * 60, 2 * 86400].map { HerdrFinder.age(createdMs: now - $0 * 1000, nowMs: now) }
        == ["45s", "12m", "3h", "2d"])
  }

  @Test func ageOfAFutureStartIsZero() {
    #expect(HerdrFinder.age(createdMs: 2000, nowMs: 1000) == "0s")
  }

  @Test func findAgentPicksTheFirstAgentOfTheShownTab() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(tabs: [HerdrTab(active: true, terminals: [term("t1", "claude-code")])]),
      HerdrSpace(
        active: true,
        tabs: [
          HerdrTab(terminals: [term("t2", "claude-code")]),
          HerdrTab(active: true, terminals: [term("t3"), term("t4", "copilot"), term("t5", "claude-code")]),
        ]),
    ])
    #expect(HerdrFinder.findAgent(layout, focusedAt: [:], patterns: patterns)?.terminal == "t4")
  }

  @Test func findAgentPicksTheAgentFocusedLast() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(
        active: true,
        tabs: [HerdrTab(active: true, terminals: [term("t1", "copilot"), term("t2", "claude-code"), term("t3")])])
    ])
    let focused = ["t1": 2, "t2": 5, "t3": 9, "t9": 12]
    #expect(HerdrFinder.findAgent(layout, focusedAt: focused, patterns: patterns)?.terminal == "t2")
    #expect(HerdrFinder.findAgent(layout, focusedAt: ["t2": 1], patterns: patterns)?.terminal == "t2")
    #expect(HerdrFinder.findAgent(layout, focusedAt: [:], patterns: patterns)?.terminal == "t1")
  }

  @Test func findAgentKnowsAnAgentNamedAfterItsProcess() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(active: true, tabs: [HerdrTab(active: true, terminals: [term("t1", "zsh"), term("t2", "2.1.332")])])
    ])
    #expect(HerdrFinder.findAgent(layout, focusedAt: [:], patterns: patterns, agents: ["t2"])?.terminal == "t2")
  }

  @Test func findAgentIsNilWithoutAnAgentInTheShownTab() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(active: true, tabs: [HerdrTab(active: true, terminals: [term("t1", "zsh")])])
    ])
    #expect(HerdrFinder.findAgent(layout, focusedAt: [:], patterns: patterns) == nil)
    #expect(HerdrFinder.findAgent(nil, focusedAt: [:], patterns: patterns) == nil)
  }

  @Test func referenceIsRelativeToTheAgentFolderWithTheLine() {
    #expect(HerdrFinder.reference(path: "/src/app/pkg/a.go", line: 12, endLine: 12, cwd: "/src/app") == "@pkg/a.go#L12")
  }

  @Test func referenceHasTheSelectedLineRange() {
    #expect(HerdrFinder.reference(path: "/src/app/a.go", line: 12, endLine: 20) == "@/src/app/a.go#L12-20")
  }

  @Test func referenceToFoldersKeepsTheTrailingSlash() {
    #expect(HerdrFinder.reference(path: "/src/app/pkg/", cwd: "/src/app") == "@pkg/")
    #expect(HerdrFinder.reference(path: "/src/app/", cwd: "/src/app") == "@./")
  }

  @Test func referenceStaysAbsoluteOutsideTheAgentFolder() {
    #expect(HerdrFinder.reference(path: "/src/application/a.go", cwd: "/src/app") == "@/src/application/a.go")
  }

  @Test func findPaneFindsTheTerminalOfThePane() {
    let layout = layout([[term("t1", pane: "p1"), term("t2", pane: "p2")]])
    #expect(HerdrFinder.findPane(layout, pane: "p2")?.terminal == "t2")
    #expect(HerdrFinder.findPane(layout, pane: "p3") == nil)
    #expect(HerdrFinder.findPane(layout, pane: nil) == nil)
  }

  @Test func findTerminalFindsTheTerminalByItsAddress() {
    let layout = layout([[term("t1", pane: "p1")], [term("t2", pane: "p2")]])
    #expect(HerdrFinder.findTerminal(layout, address: "t2")?.pane == "p2")
    #expect(HerdrFinder.findTerminal(layout, address: "t3") == nil)
    #expect(HerdrFinder.findTerminal(nil, address: "t1") == nil)
  }

  @Test func findWaitingCyclesThroughTheBlockedAgents() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(tabs: [HerdrTab(terminals: [term("t1", pane: "p1", status: "blocked")])]),
      HerdrSpace(tabs: [
        HerdrTab(terminals: [term("t2", pane: "p2", status: "working")]),
        HerdrTab(terminals: [term("t3", pane: "p3", status: "blocked")]),
      ]),
    ])
    func next(_ pane: String?) -> String? {
      return HerdrFinder.findWaiting(layout, focusedPane: pane, subAgents: nil, peeked: nil)?.terminal
    }
    #expect(next(nil) == "t1")
    #expect(next("p2") == "t1")
    #expect(next("p1") == "t3")
    #expect(next("p3") == "t1")
  }

  @Test func findWaitingIsNilWithoutBlockedAgents() {
    let layout = layout([[term("t1", pane: "p1", status: "idle")]])
    #expect(HerdrFinder.findWaiting(layout, focusedPane: nil, subAgents: nil, peeked: nil) == nil)
    #expect(HerdrFinder.findWaiting(nil, focusedPane: nil, subAgents: nil, peeked: nil) == nil)
  }

  @Test func findWaitingPeeksAtTheSubAgentsNeedingYouAfterTheirParent() {
    let layout = layout([[term("t1", pane: "p1", status: "blocked")], [term("t5", pane: "p5", status: "blocked")]])
    let subAgents = [
      HcTerminal(address: "t2", parent: "t1", state: "live", status: "error"),
      HcTerminal(address: "t3", parent: "t1", state: "live", status: "working"),
      HcTerminal(address: "t4", parent: "t3", state: "live", status: "blocked"),
      HcTerminal(address: "t6", parent: "t1", state: "finished", status: "error"),
    ]
    let first = HerdrFinder.findWaiting(layout, focusedPane: "p1", subAgents: subAgents, peeked: nil)
    #expect(first == HerdrTarget(terminal: "t2", pane: "p1", parent: "t1"))
    #expect(HerdrFinder.findWaiting(layout, focusedPane: "p1", subAgents: subAgents, peeked: "t2")?.terminal == "t4")
    #expect(HerdrFinder.findWaiting(layout, focusedPane: "p1", subAgents: subAgents, peeked: "t4")?.terminal == "t5")
    #expect(HerdrFinder.findWaiting(layout, focusedPane: "p5", subAgents: subAgents, peeked: nil)?.terminal == "t1")
  }

  @Test func findWaitingSkipsSubAgentsWithTheirOwnPane() {
    let layout = layout([[term("t1", pane: "p1", status: "working"), term("t2", pane: "p2", status: "blocked")]])
    let subAgents = [HcTerminal(address: "t2", parent: "t1", state: "live", status: "error")]
    let found = HerdrFinder.findWaiting(layout, focusedPane: "p1", subAgents: subAgents, peeked: nil)
    #expect(found == HerdrTarget(terminal: "t2", pane: "p2"))
  }

  @Test func findDoneCyclesThroughTheDoneAgents() {
    let layout = layout([
      [term("t1", "claude-code", pane: "p1", status: "done")],
      [term("t2", "copilot", pane: "p2", status: "idle")],
      [term("t3", "copilot", pane: "p3", status: "done")],
      [term("t4", "copilot", pane: "p4", status: "working")],
    ])
    #expect(HerdrFinder.findDone(layout, focusedPane: "p1")?.terminal == "t3")
    #expect(HerdrFinder.findDone(layout, focusedPane: "p3")?.terminal == "t1")
    #expect(HerdrFinder.findDone(layout, focusedPane: "p2")?.terminal == "t1")
  }

  @Test func findDoneIsNilWithoutDoneAgents() {
    #expect(HerdrFinder.findDone(layout([[term("t1", pane: "p1", status: "idle")]]), focusedPane: nil) == nil)
  }

  @Test func findWorkingCyclesThroughTheWorkingAgents() {
    let layout = layout([
      [term("t1", pane: "p1", status: "working")],
      [term("t2", pane: "p2", status: "done")],
      [term("t3", pane: "p3", status: "working")],
    ])
    #expect(HerdrFinder.findWorking(layout, focusedPane: "p1")?.terminal == "t3")
    #expect(HerdrFinder.findWorking(layout, focusedPane: "p3")?.terminal == "t1")
    #expect(HerdrFinder.findWorking(layout, focusedPane: "p2")?.terminal == "t1")
  }

  @Test func nextAgentCyclesFromTheYoungestToTheOldest() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(tabs: [HerdrTab(terminals: [term("t1", "claude-code", pane: "p1")])]),
      HerdrSpace(tabs: [
        HerdrTab(terminals: [term("t2", pane: "p2"), term("t3", "copilot", pane: "p3")]),
        HerdrTab(terminals: [term("t4", "claude-code", pane: "p4")]),
      ]),
    ])
    let createdAt = ["t1": 20, "t2": 40, "t3": 10, "t4": 30]
    func next(_ pane: String) -> String? {
      return HerdrFinder.nextAgent(layout, focusedPane: pane, createdAt: createdAt, patterns: patterns)?.terminal
    }
    #expect(next("p4") == "t1")
    #expect(next("p1") == "t3")
    #expect(next("p3") == "t4")
  }

  @Test func nextAgentStartsAtTheYoungestWhenTheFocusedPaneIsNotAnAgent() {
    let layout = layout([
      [term("t1", "claude-code", pane: "p1"), term("t2", pane: "p2"), term("t3", "copilot", pane: "p3")]
    ])
    let createdAt = ["t1": 1, "t3": 2]
    #expect(
      HerdrFinder.nextAgent(layout, focusedPane: "p2", createdAt: createdAt, patterns: patterns)?.terminal == "t3")
    #expect(HerdrFinder.nextAgent(nil, focusedPane: "p2", createdAt: [:], patterns: patterns) == nil)
  }

  @Test func duplicateSpacesMergesIntoTheShownOneElseTheFirst() {
    func space(_ id: String, _ name: String?, shown: Bool = false, machine: String? = nil) -> HerdrSpace {
      return HerdrSpace(id: id, name: name, machine: machine, active: shown)
    }
    let layout = HerdrLayout(spaces: [
      space("s1", "app"), space("s2", "ops"), space("s3", "app", shown: true), space("s4", "app"),
      space("s5", "ops"), space("s6", "ops", machine: "remote"), space("s7", nil), space("s8", nil),
    ])
    let found = HerdrFinder.duplicateSpaces(layout).map { merge in
      (merge.from.compactMap(\.id).joined(separator: "+")) + ">" + (merge.into.id ?? "")
    }
    #expect(found == ["s1+s4>s3", "s5>s2"])
  }

  @Test func duplicateSpacesIsEmptyWithoutDuplicates() {
    let single = HerdrLayout(spaces: [HerdrSpace(id: "s1", name: "app", active: true)])
    #expect(HerdrFinder.duplicateSpaces(single).isEmpty)
    #expect(HerdrFinder.duplicateSpaces(nil).isEmpty)
  }

  private func window(pid: Int, layer: Int = 0, x: Double, alpha: Double = 1) -> [String: Any] {
    let bounds = CGRect(x: x, y: 0, width: 100, height: 100).dictionaryRepresentation as NSDictionary
    return [
      kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer, kCGWindowBounds as String: bounds,
      kCGWindowAlpha as String: alpha,
    ]
  }

  @Test func findsTheOwnerOfTheFrontmostWindowAtAPoint() {
    let windows = [window(pid: 1, x: 200), window(pid: 2, x: 0), window(pid: 3, x: 0)]
    #expect(HerdrFinder.windowOwner(at: CGPoint(x: 50, y: 50), in: windows) == 2)
  }

  @Test func skipsTransparentWindowsAndTheDesktop() {
    let windows = [window(pid: 1, x: 0, alpha: 0), window(pid: 2, layer: -1, x: 0), window(pid: 3, x: 0)]
    #expect(HerdrFinder.windowOwner(at: CGPoint(x: 50, y: 50), in: windows) == 3)
  }

  @Test func hasNoOwnerOutsideTheWindows() {
    #expect(HerdrFinder.windowOwner(at: CGPoint(x: 500, y: 50), in: [window(pid: 1, x: 0)]) == nil)
  }

  @Test func isCmdClickIsOnlyCmdWithoutOtherModifiers() {
    #expect(HerdrFinder.isCmdClick(cmd: true, alt: false, shift: false, ctrl: false, fn: false))
    #expect(!HerdrFinder.isCmdClick(cmd: false, alt: false, shift: false, ctrl: false, fn: false))
    #expect(!HerdrFinder.isCmdClick(cmd: true, alt: false, shift: true, ctrl: false, fn: false))
    #expect(!HerdrFinder.isCmdClick(cmd: true, alt: true, shift: false, ctrl: false, fn: false))
  }

  @Test func orderAgentsPutsThePreferredFirstThenTheLastPicked() {
    let terminals = [
      HcTerminal(address: "t1", agent: "copilot"), HcTerminal(address: "t2", agent: "zsh"),
      HcTerminal(address: "t3", agent: "claude"), HcTerminal(address: "t4", agent: "copilot"),
      HcTerminal(address: "t5", agent: "copilot", state: "finished"),
    ]
    func order(_ last: String?, _ preferred: String?) -> [String] {
      return HerdrFinder.orderAgents(terminals, last: last, preferred: preferred, patterns: patterns).map(\.address)
    }
    #expect(order("t4", "t3") == ["t3", "t4", "t1"])
    #expect(order("t4", nil) == ["t4", "t1", "t3"])
    #expect(order("t9", "t3") == ["t3", "t1", "t4"])
    #expect(order(nil, nil) == ["t1", "t3", "t4"])
  }

  @Test func orderAgentsKeepsAnAgentNamedAfterItsProcessByItsCommand() {
    let terminals = [
      HcTerminal(address: "t1", agent: "2.1.332"), HcTerminal(address: "t2", agent: "zsh"),
      HcTerminal(address: "t3", agent: "claude-code"),
    ]
    let programs = ["t1": "claude", "t2": "zsh"]
    let agents = HerdrFinder.orderAgents(terminals, last: nil, preferred: nil, patterns: patterns) { programs[$0] }
    #expect(agents.map(\.address) == ["t1", "t3"])
  }

  @Test func aPromptIsBlankWhenOnlyItsReferenceWasTyped() {
    #expect(HerdrFinder.isBlank(prompt: "  ", reference: ""))
    #expect(HerdrFinder.isBlank(prompt: "@a.go#L2 ", reference: "@a.go#L2 "))
    #expect(!HerdrFinder.isBlank(prompt: "@a.go#L2 fix it", reference: "@a.go#L2 "))
    #expect(!HerdrFinder.isBlank(prompt: "fix it", reference: ""))
  }

  @Test func rebaseSwapsTheLeadingReferenceAndKeepsTheTypedPrompt() {
    #expect(
      HerdrFinder.rebase(prompt: "@a.go#L2 fix it", reference: "@a.go#L2", replacement: "@/src/a.go#L2")
        == "@/src/a.go#L2 fix it")
    #expect(HerdrFinder.rebase(prompt: "fix @a.go", reference: "@a.go", replacement: "@/src/a.go") == "fix @a.go")
  }

  @Test func withContextAddsTheTitleURLDetailsAndTheQuotedSelection() {
    let context = HerdrPromptContext(title: "Brave — Docs", url: "https://a.b", details: ["Tab 2"])
    let prompt = HerdrFinder.withContext(prompt: "explain this  ", context: context, selected: "\nline 1\n\nline 2\n")
    #expect(prompt == "explain this\n\nBrave — Docs\nhttps://a.b\nTab 2\n\n> line 1\n>\n> line 2")
  }

  @Test func withContextSkipsWhatIsEmpty() {
    #expect(
      HerdrFinder.withContext(prompt: "", context: HerdrPromptContext(title: "Preview — a.pdf"), selected: "  ")
        == "Preview — a.pdf")
    #expect(HerdrFinder.withContext(prompt: "why", context: nil, selected: "x") == "why\n\n> x")
  }

  @Test func isUnderMatchesTheFolderItselfAndWhatIsInsideItOnly() {
    #expect(HerdrFinder.isUnder("/src/app/a.go", folder: "/src/app/"))
    #expect(HerdrFinder.isUnder("/src/app/", folder: "/src/app"))
    #expect(!HerdrFinder.isUnder("/src/app-web/a.go", folder: "/src/app"))
    #expect(!HerdrFinder.isUnder(nil, folder: "/src/app"))
  }

  @Test func repoRootIsTheClosestFolderWithAGit() {
    let exists: (String) -> Bool = { $0 == "/src/app/.git" || $0 == "/src/app/vendor/lib/.git" }
    #expect(HerdrFinder.repoRoot(of: "/src/app/pkg/a.go", exists: exists) == "/src/app")
    #expect(HerdrFinder.repoRoot(of: "/src/app/vendor/lib/", exists: exists) == "/src/app/vendor/lib")
    #expect(HerdrFinder.repoRoot(of: "/home/.zshrc", exists: exists) == nil)
  }

  @Test func relatesFoldersInsideTheRepoElseHoldingThePath() {
    #expect(HerdrFinder.relates(folder: "/src/app/pkg", path: "/src/app/a.go", root: "/src/app"))
    #expect(!HerdrFinder.relates(folder: "/src", path: "/src/app/a.go", root: "/src/app"))
    #expect(HerdrFinder.relates(folder: "/home", path: "/home/.config/a.txt", root: nil))
    #expect(!HerdrFinder.relates(folder: "/home/.vim", path: "/home/.config/a.txt", root: nil))
    #expect(!HerdrFinder.relates(folder: nil, path: "/home/a.txt", root: nil))
  }

  @Test func findSpacePrefersTheShownRelatedSpaceElseTheDeepestOne() {
    var layout = HerdrLayout(spaces: [
      HerdrSpace(id: "s1", folder: "/src/app"), HerdrSpace(id: "s2", folder: "/src/app/pkg"),
      HerdrSpace(id: "s3", folder: "/src/ops", active: true),
    ])
    #expect(HerdrFinder.findSpace(layout, path: "/src/app/a.go", root: "/src/app", cwds: nil)?.space.id == "s2")
    #expect(HerdrFinder.findSpace(layout, path: "/src/web/a.go", root: "/src/web", cwds: nil) == nil)
    #expect(HerdrFinder.findSpace(layout, path: nil, root: nil, cwds: nil)?.space.id == "s3")
    layout.spaces[0].active = true
    layout.spaces[2].active = false
    #expect(HerdrFinder.findSpace(layout, path: "/src/app/a.go", root: "/src/app", cwds: nil)?.space.id == "s1")
  }

  @Test func findSpaceMatchesASpaceByTheLiveFolderOfItsTerminals() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(
        id: "s1", folder: "/home/.dotfiles", tabs: [HerdrTab(active: true, terminals: [term("t1")])]),
      HerdrSpace(id: "s2", folder: "/src/ops", active: true, tabs: [HerdrTab(active: true, terminals: [term("t2")])]),
    ])
    let found = HerdrFinder.findSpace(
      layout, path: "/src/infra/main.ts", root: "/src/infra", cwds: ["t1": ["/src/infra/pulumi"]])
    #expect(found?.space.id == "s1")
    #expect(found?.folder == "/src/infra/pulumi")
    #expect(HerdrFinder.findSpace(layout, path: "/src/infra/main.ts", root: "/src/infra", cwds: [:]) == nil)
  }

  @Test func findRelatedListsTheRelatedAgentsThenTerminals() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(
        active: true,
        tabs: [HerdrTab(active: true, terminals: [term("t1", pane: "pt1"), term("t2", "claude-code", pane: "pt2")])]),
      HerdrSpace(tabs: [
        HerdrTab(active: true, terminals: [term("t3", "copilot", pane: "pt3"), term("t4", "claude", pane: "pt4")])
      ]),
    ])
    let cwds = [
      "t1": ["/src/app"], "t2": ["/src/web", "/src/app/pkg"], "t3": ["/src/ops"], "t4": ["/src/app"],
    ]
    let found = HerdrFinder.findRelated(layout, path: "/src/app/a.go", root: "/src/app", cwds: cwds, patterns: patterns)
      .map { $0.terminal.terminal + "=" + $0.folder }
    #expect(found == ["t2=/src/app/pkg", "t4=/src/app", "t1=/src/app"])
    #expect(
      HerdrFinder.findRelated(layout, path: "/src/x/a.go", root: "/src/x", cwds: cwds, patterns: patterns).isEmpty)
  }

  @Test func paneLabelShowsTheSpaceBranchTabAndThePane() {
    func match(_ terminal: HerdrTerminal) -> HerdrMatch {
      return HerdrMatch(
        terminal: terminal, space: HerdrSpace(name: "infra", active: true), tab: HerdrTab(name: "2", active: true),
        folder: "/src/infra")
    }
    let agent = match(HerdrTerminal(terminal: "t1", app: "claude-code"))
    #expect(
      HerdrFinder.paneLabel(agent, branch: "main", summary: "Fix VPN alert")
        == "infra - main - 2 - claude-code: Fix VPN alert")
    #expect(HerdrFinder.paneLabel(agent, branch: "", summary: nil) == "infra - 2 - claude-code")
    #expect(
      HerdrFinder.paneLabel(match(HerdrTerminal(terminal: "t2", name: "logs")), branch: "main", summary: "x")
        == "infra - main - 2 - logs")
    #expect(
      HerdrFinder.paneLabel(match(HerdrTerminal(terminal: "t3")), branch: nil, summary: nil) == "infra - 2 - shell")
  }

  @Test func findPaneMatchGivesTheSpaceAndTabOfThePane() {
    let layout = HerdrLayout(spaces: [
      HerdrSpace(name: "app", folder: "/src/app", tabs: [HerdrTab(name: "1", terminals: [term("t1", pane: "p1")])]),
      HerdrSpace(name: "infra", tabs: [HerdrTab(name: "2", terminals: [term("t2", pane: "p2")])]),
    ])
    let found = HerdrFinder.findPaneMatch(layout, pane: "p1")
    #expect(
      [found?.space.name, found?.tab.name, found?.terminal.terminal, found?.folder] == ["app", "1", "t1", "/src/app"])
  }

  @Test func findPaneMatchIsNilForAnUnknownPane() {
    #expect(HerdrFinder.findPaneMatch(layout([[term("t1", pane: "p1")]]), pane: "p9") == nil)
  }

  @Test func paneContextShowsThePaneThenItsFolderAndBranch() {
    let match = HerdrMatch(
      terminal: HerdrTerminal(terminal: "t1", app: "claude-code"), space: HerdrSpace(name: "infra"),
      tab: HerdrTab(name: "2"), folder: "/src/infra")
    #expect(
      HerdrFinder.paneContext(match, cwd: "/src/infra/vpn", branch: "main", summary: "Fix VPN alert")
        == HerdrPromptContext(
          title: "Herdr — infra - main - 2 - claude-code: Fix VPN alert",
          details: ["Folder: /src/infra/vpn", "Branch: main"]))
  }

  @Test func paneContextLeavesOutAMissingFolderAndBranch() {
    let match = HerdrMatch(
      terminal: HerdrTerminal(terminal: "t1"), space: HerdrSpace(name: "infra"), tab: HerdrTab(name: "2"), folder: "")
    #expect(
      HerdrFinder.paneContext(match, cwd: nil, branch: "", summary: nil)
        == HerdrPromptContext(title: "Herdr — infra - 2 - shell"))
  }

  @Test func agentArgvAddsThePromptAsTheLastArgumentNoneWhenBlank() {
    let claude = HerdrSettings.NewAgent(name: "Claude Code", argv: ["claude", "--verbose"])
    #expect(HerdrFinder.agentArgv(claude, prompt: "fix @a.go") == ["claude", "--verbose", "fix @a.go"])
    #expect(HerdrFinder.agentArgv(claude, prompt: " \n") == ["claude", "--verbose"])
  }

  @Test func layoutDecodesHerdrAppOutputWithMissingFields() throws {
    let json = #"{"spaces":[{"id":"s1","name":"app","tabs":[{"name":2,"terminals":[{"terminal":"t1","pane":"p1"}]}]}]}"#
    let layout = try JSONDecoder().decode(HerdrLayout.self, from: Data(json.utf8))
    #expect(layout.spaces[0].active == false)
    #expect(layout.spaces[0].tabs[0].name == "2")
    #expect(layout.terminals.map(\.terminal) == ["t1"])
  }

  @Test func hcDetailsFoldersListTheLiveThenTheStartFolder() throws {
    let json = #"{"cwd":"/src","created_ms":5,"foreground":{"cwd":"/src/app","argv":["/bin/zsh"]}}"#
    let details = try JSONDecoder().decode(HcDetails.self, from: Data(json.utf8))
    #expect(details.folders == ["/src/app", "/src"])
    #expect(details.createdMs == 5)
  }

  @Test func hcTerminalDecodesWhere() throws {
    let json = #"{"terminals":[{"address":"t1","where":"dotfiles / 1","state":"live"}]}"#
    let list = try JSONDecoder().decode(HcList.self, from: Data(json.utf8))
    #expect(list.terminals[0].location == "dotfiles / 1")
  }
}
