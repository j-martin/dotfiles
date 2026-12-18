import Testing

@testable import NailgunCore

@Suite struct ClipJiraIssueTests {
  private let config = AtlassianSettings(url: "https://example.atlassian.net/", projects: ["ABC", "PLT"])

  @Test func parsesABareKeyOfAProject() {
    #expect(
      ClipJiraIssue.parse(" PLT-42\n", config: config)
        == ClipJiraIssue(key: "PLT-42", url: "https://example.atlassian.net/browse/PLT-42"))
  }

  @Test func ignoresTheKeysOfOtherProjectsAndOtherTexts() {
    #expect(ClipJiraIssue.parse("UTF-8", config: config) == nil)
    #expect(ClipJiraIssue.parse("see PLT-42", config: config) == nil)
    #expect(ClipJiraIssue.parse("PLT-0", config: config) == nil)
  }

  @Test func parsesABrowseURLOfTheSite() {
    #expect(
      ClipJiraIssue.parse("https://example.atlassian.net/browse/XYZ-7?focusedCommentId=1", config: config)?.key
        == "XYZ-7")
  }

  @Test func parsesTheSelectedIssueOfABoardURL() {
    let url = "https://example.atlassian.net/jira/software/c/projects/ABC/boards/1?selectedIssue=ABC-9"
    #expect(ClipJiraIssue.parse(url, config: config)?.key == "ABC-9")
  }

  @Test func ignoresTheURLsOfOtherSites() {
    #expect(ClipJiraIssue.parse("https://other.atlassian.net/browse/ABC-1", config: config) == nil)
    #expect(ClipJiraIssue.parse("https://example.atlassian.net/jira/your-work", config: config) == nil)
  }

  @Test func takesTheLookedUpFields() {
    let issue = ClipJiraIssue(key: "ABC-1", url: "u").with(
      JiraIssue(key: "ABC-1", summary: "Fix it", status: "In Progress", assignee: ""))
    #expect(issue.title == "Fix it")
    #expect(issue.reference == "ABC-1 · In Progress")
    #expect(issue.assignee == nil)
  }

  @Test func linksTheIssueTitledAfterItsSummaryOnceLookedUp() {
    let issue = ClipJiraIssue(key: "ABC-1", url: "https://example.atlassian.net/browse/ABC-1")
    #expect(ClipMarkdown.jiraLink(issue) == "[ABC-1](https://example.atlassian.net/browse/ABC-1)")
    var found = issue
    found.summary = "Fix it"
    #expect(ClipMarkdown.jiraLink(found) == "[Fix it (ABC-1)](https://example.atlassian.net/browse/ABC-1)")
  }

  @Test func makesAJiraClip() {
    let issue = ClipJiraIssue(key: "ABC-1", url: "u")
    #expect(ClipboardEntry(text: "ABC-1", date: .distantPast, jiraIssue: issue).kind == .jira)
  }

  @Test func opensTheJiraIssueOfABareKeyAndTheURLOfAText() {
    let issue = ClipJiraIssue(key: "ABC-1", url: "https://example.atlassian.net/browse/ABC-1")
    #expect(
      ClipboardEntry(text: "ABC-1", date: .distantPast, jiraIssue: issue).webURL
        == "https://example.atlassian.net/browse/ABC-1")
    #expect(
      ClipboardEntry(text: " https://example.com/a?b=1\n", date: .distantPast).webURL == "https://example.com/a?b=1")
    #expect(ClipboardEntry(text: "see https://example.com", date: .distantPast).webURL == nil)
    #expect(ClipboardEntry.redacted(date: .distantPast, app: nil).webURL == nil)
  }
}
