import Foundation
import Testing

@testable import NailgunCore

@Suite struct ClipActionsTests {
  private let date = Date(timeIntervalSince1970: 0)

  @Test func aJiraIssueMakesOrJoinsASpaceOrStartsAScratchAgent() {
    let entry = ClipboardEntry(
      text: "ABC-1", date: date,
      jiraIssue: ClipJiraIssue(key: "ABC-1", url: "https://example.atlassian.net/browse/ABC-1"))
    #expect(ClipSpaceAction.applying(to: entry) == [.createSpace, .addTask, .intake, .scratch])
  }

  @Test func aPullRequestIsAddedReviewedOrCheckedOut() {
    let entry = ClipboardEntry(
      text: "https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    #expect(
      ClipSpaceAction.applying(to: entry) == [.createSpace, .addPullRequest, .review, .checkOut, .intake, .scratch])
  }

  @Test func aPullRequestURLNotFetchedYetIsAPullRequest() {
    let entry = ClipboardEntry(text: "https://github.com/o/r/pull/1/files", date: date)
    #expect(
      ClipSpaceAction.applying(to: entry) == [.createSpace, .addPullRequest, .review, .checkOut, .intake, .scratch])
    #expect(entry.pullRequestURL == "https://github.com/o/r/pull/1")
  }

  @Test func theURLOfAFetchedPullRequestIsItsOwn() {
    let entry = ClipboardEntry(
      text: "see https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    #expect(entry.pullRequestURL == "https://github.com/o/r/pull/1")
  }

  @Test func anotherURLIsAContext() {
    let entry = ClipboardEntry(text: "https://example.com/a", date: date)
    #expect(ClipSpaceAction.applying(to: entry) == [.addContext, .intake, .scratch])
  }

  @Test func anyTextStartsWorkFromIt() {
    #expect(ClipSpaceAction.applying(to: ClipboardEntry(text: "fix the login", date: date)) == [.intake, .scratch])
  }

  @Test func aSlackLinkIsAContextOrStartsWork() {
    let entry = ClipboardEntry(text: "https://acme.slack.com/archives/C1/p1700000000000100", date: date)
    #expect(ClipSpaceAction.applying(to: entry) == [.addContext, .intake, .scratch])
  }

  @Test func aRedactedOrImageClipHasNoSpaceAction() {
    #expect(ClipSpaceAction.applying(to: ClipboardEntry(text: "x", date: date, redacted: true)).isEmpty)
    #expect(ClipSpaceAction.applying(to: ClipboardEntry(text: "", date: date, image: "/a.png")).isEmpty)
  }

  @Test func plainTextHasNothingToPasteAs() {
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "hello", date: date)).isEmpty)
  }

  @Test func richTextOrATableIsMarkdown() {
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "a", date: date, html: "/a.html")) == [.markdown])
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "a\tb\nc\td", date: date)) == [.markdown, .csv])
  }

  @Test func aTerminalTextIsACodeBlockOrUnwrapped() {
    let wrapped = String(repeating: "word ", count: 10) + "\nmore words\n"
    let entry = ClipboardEntry(text: wrapped, date: date, app: "dev.herdr.app")
    #expect(ClipPasteAction.applying(to: entry) == [.codeBlock, .unwrapped])
  }

  @Test func aTextFromAPageIsQuotedOrQuotedAsCode() {
    let entry = ClipboardEntry(
      text: "some words", date: date, source: ClipSource(title: "Docs", url: "https://x.dev"))
    #expect(ClipPasteAction.applying(to: entry) == [.quote, .quoteAsCode])
    #expect(ClipPasteAction.quote.title(for: entry) == "Quote under its page link")
  }

  @Test func aPullRequestIsAMarkdownLink() {
    let entry = ClipboardEntry(
      text: "https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    #expect(ClipPasteAction.applying(to: entry) == [.link])
  }
}
