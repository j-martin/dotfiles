import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceCdLinksTests {
  private let space = Space(
    path: "/spaces/20261215-PLT-1-fix-login",
    config: SpaceConfig(
      tasks: [SpaceTask(key: "PLT-1", title: "Fix the login", status: "In Progress")],
      contexts: [
        SpaceContext(url: "https://slack.com/archives/C1/p1", note: "origin thread"),
        SpaceContext(url: "https://github.com/org/api/pull/12"), SpaceContext(path: "/notes"),
      ],
      prs: [SpacePullRequest(url: "https://github.com/org/api/pull/12", state: "open", title: "Fix the login")]))

  @Test func linkTabsShowGitHubThenJiraAndLinks() {
    #expect(SpaceCd.linkTabs.map(\.title) == ["GitHub", "Jira", "Links"])
    #expect(SpaceCd.linkTabs.map(\.kind) == [.pullRequest, .ticket, .context])
    let tabs = SpaceCd.counted(SpaceCd.linkTabs.map { PickerTab(title: $0.title, items: ["item"]) })
    #expect(tabs.map(\.title) == ["GitHub (1)", "Jira (1)", "Links (1)"])
  }

  @Test func thePRsThenTheTicketsThenTheOtherURLs() {
    let links = SpaceCd.links(of: [space]) { "https://jira.example/browse/\($0.key)" }
    #expect(links.map(\.kind) == [.pullRequest, .ticket, .context])
    #expect(
      links.map(\.label) == [
        "api#12 · open · Fix the login", "PLT-1 · In Progress · Fix the login",
        "origin thread · https://slack.com/archives/C1/p1",
      ])
    #expect(links[1].url == "https://jira.example/browse/PLT-1")
    #expect(SpaceCd.label(links[0], withSpace: true) == "PLT-1-fix-login: api#12 · open · Fix the login")
    #expect(SpaceCd.links(of: [space]) { _ in nil }.map(\.kind) == [.pullRequest, .context])
  }

  @Test func aPRIsMergedAndATicketTransitionedWithTheirKeys() {
    #expect(SpaceCd.keys(of: .pullRequest).map(\.key) == ["e"])
    #expect(SpaceCd.keys(of: .ticket).map(\.key) == ["t"])
    #expect(SpaceCd.keys(of: .context).isEmpty)
  }

  @Test func aPRShowsItsStateReviewBranchesSizeAndDescription() {
    let json = """
      {"number": 12, "title": "Fix the login", "state": "OPEN", "isDraft": true, "author": {"login": "jo"},
       "reviewDecision": "REVIEW_REQUIRED", "mergeStateStatus": "BLOCKED", "headRefName": "feat/x",
       "baseRefName": "main", "additions": 10, "deletions": 2, "changedFiles": 3,
       "createdAt": "2026-12-01T10:00:00Z", "updatedAt": "2026-12-14T10:00:00Z", "body": "Why\\r\\nand how"}
      """
    #expect(
      SpaceCd.pullRequestText(from: Data(json.utf8)) == """
        #12: Fix the login
        open · draft · REVIEW_REQUIRED · merge blocked
        Author: jo
        Branch: feat/x → main
        3 files, +10 −2
        Created 2026-12-01, updated 2026-12-14

        Why
        and how
        """)
  }

  @Test func aJiraIssueShowsItsStatusPeopleDatesAndDescription() {
    let json = """
      {"fields": {"summary": "Fix the login", "status": {"name": "In Progress"}, "issuetype": {"name": "Story"},
       "priority": {"name": "High"}, "assignee": null, "reporter": {"displayName": "Jo"},
       "created": "2026-12-01T10:00:00.000-0500", "updated": "2026-12-14T10:00:00.000-0500", "labels": ["auth"],
       "description": "Users cannot log in"}}
      """
    #expect(
      JiraClient.detailsText("PLT-1", from: Data(json.utf8)) == """
        PLT-1: Fix the login
        In Progress · Story · priority High
        Assignee: unassigned
        Reporter: Jo
        Created 2026-12-01, updated 2026-12-14
        Labels: auth

        Users cannot log in
        """)
  }

  @Test func detailsLoadedOnDemandAreFetchedOnceWhenFirstShownThenCached() throws {
    let temp = try TemporaryDirectory()
    let cache = SpaceCdCache(path: temp.path + "/nailgun.sqlite")
    let fetched = Concurrent.Locked<[Int]>([])
    let done = DispatchSemaphore(value: 0)
    let details = SpaceCd.loadOnDemand(keys: ["pr:a", "pr:b"], cache: cache) { index in
      fetched.withLock { $0.append(index) }
      done.signal()
      return "fresh \(index)"
    }
    #expect(fetched.withLock { $0 }.isEmpty)
    #expect(details.text(1).hasPrefix("⟳ Loading…"))
    _ = details.text(1)
    done.wait()
    while details.entry(1).updating {
      Thread.sleep(forTimeInterval: 0.01)
    }
    #expect(fetched.withLock { $0 } == [1])
    #expect(details.entry(1).text == "fresh 1")
    #expect(SpaceCdCache(path: temp.path + "/nailgun.sqlite").entry("pr:b")?.text == "fresh 1")
  }

  @Test func theCacheDropsTheURLsNotUpdatedForAMonth() throws {
    let temp = try TemporaryDirectory()
    let cache = SpaceCdCache(path: temp.path + "/nailgun.sqlite")
    cache.store("pr:old", text: "old", updated: Date(timeIntervalSinceNow: -40 * 86_400))
    cache.store("pr:new", text: "new", updated: Date())
    #expect(cache.entry("pr:old") == nil)
    #expect(cache.entry("pr:new")?.text == "new")
  }
}
