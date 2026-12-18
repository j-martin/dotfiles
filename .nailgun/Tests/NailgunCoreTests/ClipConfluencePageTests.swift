import Foundation
import Testing

@testable import NailgunCore

@Suite struct ClipConfluencePageTests {
  private let config = AtlassianSettings(url: "https://example.atlassian.net", projects: ["ABC"])

  @Test func parsesAPageURL() {
    let page = ClipConfluencePage.parse(
      "https://example.atlassian.net/wiki/spaces/ENG/pages/123/Release+Notes%3F", config: config)
    #expect(page?.space == "ENG")
    #expect(page?.id == "123")
    #expect(page?.title == "Release Notes?")
  }

  @Test func ignoresAnotherPath() {
    #expect(ClipConfluencePage.parse("https://example.atlassian.net/browse/ABC-1", config: config) == nil)
  }

  @Test func usesTheConfiguredPath() {
    let custom = AtlassianSettings(url: "https://example.com/", projects: [], confluencePath: "/confluence")
    #expect(ClipConfluencePage.parse("https://example.com/confluence/display/X", config: custom)?.space == nil)
    #expect(ClipConfluencePage.parse("https://example.com/wiki/x", config: custom) == nil)
  }

  @Test func groupsThePagesOfTheSameID() {
    let a = ClipConfluencePage.parse("https://example.atlassian.net/wiki/spaces/ENG/pages/123/A", config: config)
    let b = ClipConfluencePage.parse("https://example.atlassian.net/wiki/spaces/ENG/pages/123/B#x", config: config)
    #expect(a?.groupKey == b?.groupKey)
  }

  @Test func decodesTheDefaultPath() throws {
    let config = try JSONDecoder().decode(AtlassianSettings.self, from: Data(#"{"url": "u", "projects": []}"#.utf8))
    #expect(config.confluencePath == "/wiki")
  }

  @Test func decodesTheIgnoredStatusesAlone() throws {
    let config = try JSONDecoder().decode(AtlassianSettings.self, from: Data(#"{"ignoredStatuses": ["Backlog"]}"#.utf8))
    #expect(config == AtlassianSettings(ignoredStatuses: ["Backlog"]))
    #expect(!config.hasSite)
  }
}

@Suite struct ClipboardGroupsTests {
  private func pullRequest(_ number: Int, _ text: String) -> ClipboardEntry {
    return ClipboardEntry(
      text: text, date: Date(timeIntervalSince1970: 0),
      pullRequest: ClipPullRequest(repository: "o/r", number: number, title: "t", author: "a", state: "Open"))
  }

  @Test func groupsTheCopiesOfThePullRequest() {
    let entries = [
      pullRequest(1, "https://github.com/o/r/pull/1/changes"), ClipboardEntry(text: "x", date: Date()),
      pullRequest(2, "https://github.com/o/r/pull/2"), pullRequest(1, "https://github.com/o/r/pull/1"),
    ]
    #expect(ClipboardKind.groups(entries) == [[0, 3], [1], [2]])
  }

  @Test func groupsTheGitHubJiraConfluenceAndSlackTabs() {
    #expect(ClipboardKind.allCases.filter(\.isGrouped) == [.pullRequest, .jira, .confluence, .slack])
    #expect(ClipboardKind.pullRequest.title == "GitHub")
  }
}
