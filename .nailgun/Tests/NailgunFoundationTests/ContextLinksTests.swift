import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct ContextLinksTests {
  let sources = SpacesSettings.defaultContextSources

  @Test func findsURLsWithoutTrailingPunctuation() {
    let text =
      "See https://x.slack.com/archives/C1/p2, and (https://notes.granola.ai/d/abc). Again https://x.slack.com/archives/C1/p2"
    #expect(ContextLinks.urls(in: text) == ["https://x.slack.com/archives/C1/p2", "https://notes.granola.ai/d/abc"])
  }

  @Test(arguments: [
    ("https://team.slack.com/archives/C1", true), ("https://x.atlassian.net/wiki/spaces/A/pages/1", true),
    ("https://x.atlassian.net/browse/PLT-1", false), ("https://example.com/slack.com", false),
  ])
  func knowsSources(_ url: String, _ known: Bool) {
    #expect(ContextLinks.isKnown(url, sources: sources) == known)
  }

  @Test func findsEveryTicketOnce() {
    #expect(SpaceName.tickets(in: "PLT-1 and xPLT-9, PLT-2 then PLT-1") == ["PLT-1", "PLT-2"])
  }

  @Test func mergesTheSourcesOfEachFile() throws {
    let temp = try TemporaryDirectory()
    let shared = try temp.file("public.yaml", "spaces:\n  contextSources: [figma.com]\n")
    let mine = try temp.file("private.yaml", "spaces:\n  contextSources: [wiki.internal]\n")
    let settings = SpacesSettings.load(paths: [shared, mine])
    #expect(settings.contextSources == SpacesSettings.defaultContextSources + ["figma.com", "wiki.internal"])
  }
}

@Suite struct SpaceContextFinderTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)
  let slack = "https://team.slack.com/archives/C1/p2"

  private func finder(_ workspace: Workspace, _ prompter: ScriptedPrompter, interactive: Bool = true)
    -> SpaceContextFinder
  {
    return SpaceContextFinder(
      actions: workspace.actions(prompter), interactive: interactive,
      ignoredHostsPath: workspace.temp.path + "/ignored-hosts")
  }

  @Test func addsKnownLinksOnceWithTheirSource() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    let found = [FoundLink(url: slack, note: "from PLT-1"), FoundLink(url: slack, note: "from PLT-2")]
    let recorded = try finder(workspace, ScriptedPrompter()).record(found, in: space)
    #expect(recorded.config.contexts == [SpaceContext(url: slack, note: "from PLT-1")])
    #expect(try String(contentsOfFile: space.path + "/AGENTS.md", encoding: .utf8).contains(slack))
  }

  @Test func neverAddsBackARemovedLink() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    let found = [FoundLink(url: slack, note: "from PLT-1")]
    try finder(workspace, ScriptedPrompter()).record(found, in: space)
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
    try SpaceYAML.replace(key: "contexts", with: .list([]), in: text)
      .write(toFile: space.configPath, atomically: true, encoding: .utf8)
    let again = try finder(workspace, ScriptedPrompter()).record(found, in: space)
    #expect(again.config.contexts.isEmpty)
    #expect(again.config.contextsIgnored == [slack])
  }

  @Test func asksAboutUnknownLinksAndRemembersIgnoredHosts() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[3]]
    let found = [
      FoundLink(url: "https://tool.example/a", note: "from PLT-1"),
      FoundLink(url: "https://tool.example/b", note: "from PLT-1"),
      FoundLink(url: "https://github.com/org/api/pull/1", note: "from PLT-1"),
    ]
    let recorded = try finder(workspace, prompter).record(found, in: space)
    #expect(recorded.config.contexts.isEmpty)
    #expect(prompter.asked.count == 1)
    #expect(try String(contentsOfFile: workspace.temp.path + "/ignored-hosts", encoding: .utf8) == "tool.example\n")
  }

  @Test func trustsAHostAddingItsOtherLinksWithoutAsking() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    var trusted: [String] = []
    let finder = SpaceContextFinder(
      actions: workspace.actions(prompter), interactive: true, ignoredHostsPath: workspace.temp.path + "/hosts",
      trustHost: { trusted.append($0) })
    let recorded = try finder.record(
      [
        FoundLink(url: "https://wiki.internal/a", note: "from PLT-1"),
        FoundLink(url: "https://wiki.internal/b", note: "from PLT-2"),
      ], in: space)
    #expect(trusted == ["wiki.internal"])
    #expect(recorded.config.contexts.map(\.url) == ["https://wiki.internal/a", "https://wiki.internal/b"])
    #expect(prompter.asked.count == 1)
  }

  @Test func addsATrustedHostToTheSettingsOnce() throws {
    let text = SpacesSettingsFile.appendContextSource("wiki.internal", to: "spaces:\n  branchTitleLength: 40\n")
    #expect(text == "spaces:\n  branchTitleLength: 40\n  contextSources:\n    - wiki.internal\n")
    #expect(SpacesSettingsFile.appendContextSource("wiki.internal", to: text) == text)
  }

  @Test func leavesUnknownLinksWhenItCannotAsk() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    let recorded = try finder(workspace, ScriptedPrompter(), interactive: false).record(
      [FoundLink(url: "https://tool.example/a", note: "from PLT-1")], in: space)
    #expect(recorded.config.contexts.isEmpty)
  }

  @Test func syncAddsTheLinksOfTheTickets() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix", date: date, repositories: [])
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix")]
    tracker.taskLinks = ["PLT-1": [slack, "https://x.atlassian.net/browse/PLT-3"]]
    let synced = try SpaceNetworkSync(
      settings: workspace.settings, trackers: tracker.trackers, pullRequests: nil,
      contexts: finder(workspace, ScriptedPrompter()), report: { _ in }
    ).sync(space, store: actions.store)
    #expect(synced.config.contexts == [SpaceContext(url: slack, note: "from PLT-1")])
  }
}
