import Foundation
import Testing

@testable import NailgunCore

@Suite struct ClipActionsTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let oneLine: [ClipPasteAction] = [.plainQuote, .plainCodeBlock, .inlineCode, .details, .richCode]
  private let lines: [ClipPasteAction] = [.plainQuote, .plainCodeBlock, .details, .richCode]

  @Test func aJiraIssueMakesOrJoinsASpaceOrStartsAScratchAgent() {
    let entry = ClipboardEntry(
      text: "ABC-1", date: date,
      jiraIssue: ClipJiraIssue(key: "ABC-1", url: "https://example.atlassian.net/browse/ABC-1"))
    #expect(ClipSpaceAction.applying(to: entry) == [.createSpace, .addTask, .intake, .promptAgent, .scratch])
  }

  @Test func aPullRequestIsAddedReviewedOrCheckedOut() {
    let entry = ClipboardEntry(
      text: "https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    #expect(
      ClipSpaceAction.applying(to: entry) == [
        .createSpace, .addPullRequest, .review, .checkOut, .intake, .promptAgent, .scratch,
      ])
  }

  @Test func aPullRequestURLNotFetchedYetIsAPullRequest() {
    let entry = ClipboardEntry(text: "https://github.com/o/r/pull/1/files", date: date)
    #expect(
      ClipSpaceAction.applying(to: entry) == [
        .createSpace, .addPullRequest, .review, .checkOut, .intake, .promptAgent, .scratch,
      ])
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
    #expect(ClipSpaceAction.applying(to: entry) == [.addContext, .intake, .promptAgent, .scratch])
  }

  @Test func anyTextStartsWorkFromIt() {
    #expect(
      ClipSpaceAction.applying(to: ClipboardEntry(text: "fix the login", date: date)) == [
        .intake, .promptAgent, .scratch,
      ])
  }

  @Test func aSlackLinkIsAContextOrStartsWork() {
    let entry = ClipboardEntry(text: "https://acme.slack.com/archives/C1/p1700000000000100", date: date)
    #expect(ClipSpaceAction.applying(to: entry) == [.addContext, .intake, .promptAgent, .scratch])
  }

  @Test func aRedactedClipHasNoSpaceAction() {
    #expect(ClipSpaceAction.applying(to: ClipboardEntry(text: "x", date: date, redacted: true)).isEmpty)
  }

  @Test func anImageClipOnlyPromptsAnAgent() {
    #expect(ClipSpaceAction.applying(to: ClipboardEntry(text: "", date: date, image: "/a.png")) == [.promptAgent])
  }

  @Test func anyTextIsQuotedCodeOrDetails() {
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "hello", date: date)) == oneLine)
  }

  @Test func onlyOneLineIsInlineCode() {
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "a\nb", date: date)) == lines)
  }

  @Test func plainActionsAreMarkdown() {
    #expect(ClipPasteAction.plainQuote.plainText("a\nb") == "> a\n> b")
    #expect(ClipPasteAction.inlineCode.plainText("a`b") == "``a`b``")
    #expect(ClipPasteAction.link.plainText("a") == nil)
  }

  @Test func richTextOrATableIsMarkdown() {
    #expect(
      ClipPasteAction.applying(to: ClipboardEntry(text: "a", date: date, html: "/a.html")) == [.markdown] + oneLine)
    #expect(ClipPasteAction.applying(to: ClipboardEntry(text: "a\tb\nc\td", date: date)) == [.markdown, .csv] + lines)
  }

  @Test func aTerminalTextIsACodeBlockOrUnwrapped() {
    let wrapped = String(repeating: "word ", count: 10) + "\nmore words\n"
    let entry = ClipboardEntry(text: wrapped, date: date, app: "dev.herdr.app")
    #expect(ClipPasteAction.applying(to: entry) == [.codeBlock, .unwrapped] + lines)
  }

  @Test func aTextFromAPageIsQuotedOrQuotedAsCode() {
    let entry = ClipboardEntry(
      text: "some words", date: date, source: ClipSource(title: "Docs", url: "https://x.dev"))
    #expect(ClipPasteAction.applying(to: entry) == [.quote, .quoteAsCode] + oneLine)
    #expect(ClipPasteAction.quote.title(for: entry) == "Quote under its page link")
  }

  @Test func aPullRequestIsAMarkdownLink() {
    let entry = ClipboardEntry(
      text: "https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    #expect(ClipPasteAction.applying(to: entry) == [.link] + oneLine)
  }

  @Test func eachActionHasTheOutputItPastes() {
    let entry = ClipboardEntry(
      text: "some words", date: date, source: ClipSource(title: "Docs", url: "https://x.dev"))
    let html = "<p>some <b>words</b></p>"
    #expect(ClipPasteAction.markdown.output(for: entry, html: html) == "some **words**")
    #expect(ClipPasteAction.quote.output(for: entry, html: html)?.contains("> some **words**") == true)
    #expect(ClipPasteAction.quoteAsCode.output(for: entry, html: html)?.contains("```") == true)
    #expect(ClipPasteAction.inlineCode.output(for: entry, html: nil) == "`some words`")
    #expect(ClipPasteAction.csv.output(for: entry, html: nil) == nil)
    #expect(
      ClipPasteAction.csv.output(for: ClipboardEntry(text: "a\tb\nc\td", date: date), html: nil) == "a,b\r\nc,d\r\n")
  }

  @Test func offersCSVForAMarkdownTableButNotMarkdown() {
    let entry = ClipboardEntry(text: "| a | b |\n|---|---|\n| 1 | 2 |", date: date)
    let actions = ClipPasteAction.applying(to: entry)
    #expect(actions.contains(.csv))
    #expect(!actions.contains(.markdown))
    #expect(!ClipPasteAction.applying(to: ClipboardEntry(text: "a - b | c", date: date)).contains(.csv))
  }

  @Test func pastesCodeAsMonospacedRichText() {
    #expect(ClipPasteAction.richCode.html("a < b")?.hasPrefix("<code style=\"font-family: Menlo") == true)
    #expect(ClipPasteAction.richCode.html("a < b")?.contains("a &lt; b") == true)
    #expect(ClipPasteAction.richCode.html("one\ntwo")?.hasPrefix("<pre ") == true)
    #expect(ClipPasteAction.plainQuote.html("x") == nil)
  }
}
