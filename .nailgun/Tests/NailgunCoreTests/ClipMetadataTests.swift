import Foundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct ClipMetadataTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let pullRequest = ClipPullRequest(
    repository: "nestoca/catalog", number: 42, title: "Add the thing", author: "jm", state: "Open")

  @Test func parsesPullRequestURLs() {
    #expect(
      GitHubPullRequestURL.parse(" https://github.com/nestoca/catalog/pull/42/files#diff-1\n")
        == GitHubPullRequestURL(owner: "nestoca", repository: "catalog", number: 42))
    #expect(GitHubPullRequestURL.parse("https://github.com/nestoca/catalog/issues/42") == nil)
    #expect(GitHubPullRequestURL.parse("see https://github.com/nestoca/catalog/pull/42") == nil)
  }

  @Test func readsThePullRequestOfTheAPI() throws {
    let json = """
      {"number": 42, "title": "Add the thing", "state": "closed", "draft": false, "merged_at": "2026-11-30T00:00:00Z",
       "user": {"login": "jm"}, "base": {"repo": {"full_name": "nestoca/catalog"}}}
      """
    let read = try ClipPullRequest(apiJSON: Data(json.utf8))
    #expect(
      read
        == ClipPullRequest(
          repository: "nestoca/catalog", number: 42, title: "Add the thing", author: "jm", state: "Merged"))
  }

  @Test func readsTheDetailsShownInThePreview() throws {
    let json = """
      {"number": 42, "title": "T", "state": "open", "user": {"login": "jm"},
       "base": {"ref": "main", "repo": {"full_name": "o/r"}}, "head": {"ref": "feature"},
       "body": "<!-- template\\nnote -->\\nWhy\\r\\nand how", "additions": 120, "deletions": 30, "changed_files": 5,
       "updated_at": "2026-11-30T10:00:00Z"}
      """
    let read = try ClipPullRequest(apiJSON: Data(json.utf8))
    #expect(read.body == "Why\nand how")
    #expect(read.headBranch == "feature")
    #expect(read.baseBranch == "main")
    #expect(read.additions == 120 && read.deletions == 30 && read.changedFiles == 5)
    #expect(read.updatedAt == "2026-11-30T10:00:00Z")
  }

  @Test func previewsThePullRequestThenItsDescription() {
    var pullRequest = ClipPullRequest(
      repository: "o/r", number: 42, title: "Add the thing", author: "jm", state: "Open", body: "Why\nand how",
      headBranch: "feature", baseBranch: "main", additions: 120, deletions: 30, changedFiles: 5,
      updatedAt: "2026-11-30T10:00:00Z")
    #expect(
      pullRequest.preview(updated: "2 hr. ago")
        == "Add the thing\no/r#42 · Open · @jm\nfeature → main · +120 −30 in 5 files\nUpdated 2 hr. ago\n\nWhy\nand how"
    )
    pullRequest.body = nil
    pullRequest.additions = nil
    #expect(pullRequest.preview(updated: nil) == "Add the thing\no/r#42 · Open · @jm\nfeature → main")
  }

  @Test func readsTheHistoryOfPullRequestsWithoutDetails() throws {
    let yaml = "repository: o/r\nnumber: 1\ntitle: T\nauthor: a\nstate: Open\n"
    let read = try YAMLDecoder().decode(ClipPullRequest.self, from: yaml)
    #expect(read.body == nil && read.number == 1)
  }

  @Test func namesTheStateOfOpenDraftAndClosedPullRequests() {
    #expect(ClipPullRequest.state(apiState: "open", draft: false, merged: false) == "Open")
    #expect(ClipPullRequest.state(apiState: "open", draft: true, merged: false) == "Draft")
    #expect(ClipPullRequest.state(apiState: "closed", draft: false, merged: false) == "Closed")
  }

  @Test func linksAPullRequestInMarkdown() {
    #expect(
      ClipMarkdown.pullRequestLink(pullRequest, url: "https://github.com/nestoca/catalog/pull/42")
        == "[Add the thing (nestoca/catalog#42)](https://github.com/nestoca/catalog/pull/42)")
  }

  @Test func quotesTheTextUnderTheLinkOfItsPage() {
    let source = ClipSource(title: "A page", url: "https://e.com/a")
    #expect(
      ClipMarkdown.quote("first\nsecond", source: source) == "[A page](https://e.com/a)\n\n> first\n> second")
  }

  @Test func pullRequestClipsHaveTheirOwnKind() {
    #expect(ClipboardEntry(text: "u", date: date, pullRequest: pullRequest).kind == .pullRequest)
    #expect(ClipboardKind.pullRequest.title == "GitHub")
    #expect(ClipboardKind.pullRequest.label == "Pull Request")
  }

  @Test func searchesThePullRequestAndPageTitles() {
    let entry = ClipboardEntry(
      text: "u", date: date, source: ClipSource(title: "A page", url: "https://e.com"), pullRequest: pullRequest)
    #expect(entry.searchText == "u Add the thing nestoca/catalog#42 A page")
  }

  @Test func annotatesTheLatestEntryWithTheText() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "a", date: date))
    history.record(ClipboardEntry(text: "b", date: date))
    #expect(history.annotate(text: "a") { $0.pullRequest = pullRequest })
    #expect(history.entries.map(\.pullRequest) == [nil, pullRequest])
    #expect(!history.annotate(text: "missing") { $0.pullRequest = pullRequest })
  }

  @Test func savesTheMetadataOfAnEntry() throws {
    let path = NSTemporaryDirectory() + "nailgun-history-\(UUID().uuidString).yaml"
    defer { try? FileManager.default.removeItem(atPath: path) }
    var history = ClipboardHistory(size: 5)
    let source = ClipSource(title: "A page", url: "https://e.com")
    history.record(ClipboardEntry(text: "t", date: date, source: source, pullRequest: pullRequest))
    try history.write(path: path)
    let read = ClipboardHistory.read(path: path, size: 5).entries.first
    #expect(read?.source == source)
    #expect(read?.pullRequest == pullRequest)
  }
}

@Suite struct PullRequestCacheTests {
  private let pullRequest = ClipPullRequest(repository: "o/r", number: 1, title: "T", author: "a", state: "Open")

  @Test func returnsAPullRequestUntilItExpires() {
    var cache = PullRequestCache(lifetime: 300)
    cache.store(pullRequest, key: "repos/o/r/pulls/1", now: Date(timeIntervalSince1970: 0))
    #expect(cache.fresh("repos/o/r/pulls/1", now: Date(timeIntervalSince1970: 299)) == pullRequest)
    #expect(cache.fresh("repos/o/r/pulls/1", now: Date(timeIntervalSince1970: 301)) == nil)
    #expect(cache.fresh("repos/o/r/pulls/2", now: Date(timeIntervalSince1970: 0)) == nil)
  }

  @Test func listsTheStaleKeysOnceEach() {
    var cache = PullRequestCache(lifetime: 300)
    cache.store(pullRequest, key: "a", now: Date(timeIntervalSince1970: 0))
    #expect(cache.stale(["a", "b", "b", "c"], now: Date(timeIntervalSince1970: 10)) == ["b", "c"])
  }
}

@Suite struct ClipboardMetadataDedupeTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let pageA = ClipSource(title: "A", url: "https://e.com/a")
  private let pageB = ClipSource(title: "B", url: "https://e.com/b")

  @Test func keepsAnOlderCopyWithMetadataWhenTheSameTextIsCopiedAgain() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "tables", date: date, source: pageA))
    history.record(ClipboardEntry(text: "tables", date: date))
    #expect(history.entries.map(\.source) == [nil, pageA])
  }

  @Test func keepsTheSameTextCopiedFromAnotherPage() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "tables", date: date, source: pageA))
    history.record(ClipboardEntry(text: "tables", date: date))
    history.annotate(text: "tables") { $0.source = pageB }
    #expect(history.entries.map(\.source) == [pageB, pageA])
  }

  @Test func dropsTheOlderCopyOnceTheNewOneHasTheSameMetadata() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "tables", date: date, source: pageA))
    history.record(ClipboardEntry(text: "other", date: date))
    history.record(ClipboardEntry(text: "tables", date: date))
    history.annotate(text: "tables") { $0.source = pageA }
    #expect(history.entries.map(\.text) == ["tables", "other"])
    #expect(history.entries.first?.source == pageA)
  }

  @Test func stillDropsAnOlderCopyWithoutMetadata() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "a", date: date))
    history.record(ClipboardEntry(text: "a", date: date))
    #expect(history.entries.count == 1)
  }
}

@Suite struct ClipPageURLTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let page = ClipSource(title: "A page", url: "https://e.com/a")

  @Test func knowsAClipIsTheURLOfItsPage() {
    #expect(ClipboardEntry(text: " https://e.com/a\n", date: date, source: page).isPageURL)
    #expect(!ClipboardEntry(text: "some text", date: date, source: page).isPageURL)
    #expect(!ClipboardEntry(text: "https://e.com/a", date: date).isPageURL)
  }

  @Test func linksThePageOfAURLClip() {
    #expect(ClipMarkdown.pageLink(page) == "[A page](https://e.com/a)")
  }

  @Test func linksAPageURLClip() {
    let entry = ClipboardEntry(text: "https://e.com/a", date: date, source: page)
    #expect(ClipMarkdown.link(entry) == "[A page](https://e.com/a)")
  }

  @Test func hasNoLinkWithoutMetadata() {
    #expect(ClipMarkdown.link(ClipboardEntry(text: "https://e.com/a", date: date)) == nil)
  }

  @Test func linksATextFromAnOlderCopyKnowingItsTitle() {
    let entries = [
      ClipboardEntry(text: "https://e.com/a", date: date), ClipboardEntry(text: "other", date: date),
      ClipboardEntry(text: "https://e.com/a\n", date: date, source: page),
    ]
    #expect(ClipMarkdown.link(forText: "https://e.com/a", in: entries) == "[A page](https://e.com/a)")
  }

  @Test func hasNoLinkForATextNoCopyKnows() {
    let entries = [ClipboardEntry(text: "https://e.com/a", date: date)]
    #expect(ClipMarkdown.link(forText: "https://e.com/a", in: entries) == nil)
    #expect(ClipMarkdown.link(forText: "https://e.com/b", in: entries) == nil)
  }
}

@Suite struct ClipDetailsTests {
  private let date = Date(timeIntervalSince1970: 0)

  @Test func listsThePageThePullRequestTheAppAndWhen() {
    let entry = ClipboardEntry(
      text: "t", date: date, source: ClipSource(title: "A page", url: "https://e.com/a"),
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "T", author: "jm", state: "Open"))
    #expect(
      ClipDetails.text(entry, app: "Brave Browser", copied: "2 min. ago")
        == "Page    A page\nURL     https://e.com/a\nPR      o/r#1 · Open · @jm\nApp     Brave Browser\nCopied  2 min. ago"
    )
  }

  @Test func hasNoDetailsWithoutMetadata() {
    #expect(ClipDetails.text(ClipboardEntry(text: "t", date: date), app: "Emacs", copied: "now") == nil)
  }
}

@Suite struct ClipOptionsTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let page = ClipSource(title: "A page", url: "https://e.com/a")

  @Test func offersNothingForAPlainText() {
    #expect(ClipOptions.options(for: ClipboardEntry(text: "plain", date: date), html: nil) == [])
  }

  @Test func offersAMarkdownTableAndCSVForATabSeparatedText() {
    let options = ClipOptions.options(for: ClipboardEntry(text: "a\tb", date: date), html: nil)
    #expect(options.map(\.title) == ["Markdown table", "CSV"])
    #expect(options.map(\.text) == ["| a   | b   |\n| --- | --- |", "a,b\r\n"])
  }

  @Test func offersMarkdownAndTheQuotesOfARichTextFromAPage() {
    let entry = ClipboardEntry(text: "Bold", date: date, html: "/h.html", source: page)
    let options = ClipOptions.options(for: entry, html: "<p><b>Bold</b></p>")
    #expect(
      options.map(\.title) == ["Markdown", "Quote under its page link", "Quote as code under its page link"])
    #expect(options.map(\.text).prefix(2) == ["**Bold**", "[A page](https://e.com/a)\n\n> **Bold**"])
  }

  @Test func offersTheLinkOfAPageURL() {
    let entry = ClipboardEntry(text: "https://e.com/a", date: date, source: page)
    #expect(
      ClipOptions.options(for: entry, html: nil)
        == [ClipOption(title: "Markdown link", text: "[A page](https://e.com/a)")])
  }

  @Test func offersTheLinkOfAPullRequest() {
    let pullRequest = ClipPullRequest(repository: "o/r", number: 1, title: "T", author: "a", state: "Open")
    let entry = ClipboardEntry(text: "https://github.com/o/r/pull/1", date: date, pullRequest: pullRequest)
    #expect(
      ClipOptions.options(for: entry, html: nil).map(\.text) == ["[T (o/r#1)](https://github.com/o/r/pull/1)"])
  }

  @Test func offersNothingForASecret() {
    #expect(ClipOptions.options(for: .redacted(date: date, app: nil), html: nil) == [])
  }
}

@Suite struct ClipCommentTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let pullRequest = ClipPullRequest(repository: "o/r", number: 42, title: "T", author: "a", state: "Open")
  private let comment = ClipComment(kind: "Comment", author: "jm", body: "Looks good\nShip it")

  @Test func parsesTheCommentOfAPullRequestURL() {
    let base = "https://github.com/o/r/pull/42"
    #expect(GitHubPullRequestURL.parse(base + "#issuecomment-11")?.comment == .issueComment(11))
    #expect(GitHubPullRequestURL.parse(base + "#discussion_r22")?.comment == .reviewComment(22))
    #expect(GitHubPullRequestURL.parse(base + "/files#r33")?.comment == .reviewComment(33))
    #expect(GitHubPullRequestURL.parse(base + "#pullrequestreview-44")?.comment == .review(44))
    #expect(GitHubPullRequestURL.parse(base + "/files")?.comment == nil)
  }

  @Test func givesTheAPIPathOfEachComment() {
    let url = { GitHubPullRequestURL.parse("https://github.com/o/r/pull/42" + $0)?.commentAPIPath }
    #expect(url("#issuecomment-11") == "repos/o/r/issues/comments/11")
    #expect(url("#discussion_r22") == "repos/o/r/pulls/comments/22")
    #expect(url("#pullrequestreview-44") == "repos/o/r/pulls/42/reviews/44")
  }

  @Test func readsTheCommentsOfTheAPI() throws {
    let issue = #"{"user": {"login": "jm"}, "body": "Hi\r\nthere"}"#
    #expect(
      try ClipComment(apiJSON: Data(issue.utf8), reference: .issueComment(1))
        == ClipComment(kind: "Comment", author: "jm", body: "Hi\nthere"))
    let review = #"{"user": {"login": "jm"}, "body": "Nit", "path": "a.go", "line": null, "original_line": 7}"#
    #expect(
      try ClipComment(apiJSON: Data(review.utf8), reference: .reviewComment(2))
        == ClipComment(kind: "Review comment", author: "jm", body: "Nit", path: "a.go", line: 7))
    let approval = #"{"user": {"login": "jm"}, "body": "", "state": "APPROVED"}"#
    #expect(
      try ClipComment(apiJSON: Data(approval.utf8), reference: .review(3))
        == ClipComment(kind: "Review", author: "jm", body: "", state: "Approved"))
  }

  @Test func quotesTheCommentUnderItsLink() {
    #expect(
      ClipMarkdown.commentQuote(comment, pullRequest: pullRequest, url: "https://github.com/o/r/pull/42#issuecomment-1")
        == "[Comment by @jm on T (o/r#42)](https://github.com/o/r/pull/42#issuecomment-1)\n\n> Looks good\n> Ship it")
  }

  @Test func previewsTheCommentWithItsFileAndLine() {
    let comment = ClipComment(kind: "Review comment", author: "jm", body: "Nit", path: "a.go", line: 7)
    #expect(comment.preview(pullRequest: pullRequest) == "Review comment by @jm on T (o/r#42)\na.go:7\n\nNit")
  }

  @Test func offersTheLinkAndTheQuoteOfAComment() {
    let entry = ClipboardEntry(
      text: "https://github.com/o/r/pull/42#issuecomment-1", date: date, pullRequest: pullRequest, comment: comment)
    #expect(entry.canQuote)
    #expect(
      ClipOptions.options(for: entry, html: nil).map(\.title) == ["Markdown link", "Quote the comment"])
    #expect(
      ClipOptions.options(for: entry, html: nil).first?.text
        == "[Comment by @jm on T (o/r#42)](https://github.com/o/r/pull/42#issuecomment-1)")
  }
}

@Suite struct ClipCommitTests {
  private let date = Date(timeIntervalSince1970: 0)
  private let sha = "0123456789abcdef0123456789abcdef01234567"

  @Test func recognizesCopiedSHAs() {
    #expect(ClipCommit.sha(in: " 0123abc\n") == "0123abc")
    #expect(ClipCommit.sha(in: sha) == sha)
    #expect(ClipCommit.sha(in: "0123ab") == nil)
    #expect(ClipCommit.sha(in: "0123abg") == nil)
    #expect(ClipCommit.sha(in: "fix 0123abc") == nil)
  }

  @Test func turnsGitHubRemotesIntoTheirRepository() {
    #expect(ClipCommit.gitHubRepository(remote: "git@github.com:nestoca/catalog.git") == "nestoca/catalog")
    #expect(ClipCommit.gitHubRepository(remote: "https://github.com/nestoca/catalog") == "nestoca/catalog")
    #expect(ClipCommit.gitHubRepository(remote: "ssh://git@github.com/nestoca/catalog.git\n") == "nestoca/catalog")
    #expect(ClipCommit.gitHubRepository(remote: "git@gitlab.com:o/r.git") == nil)
  }

  @Test func readsTheCommitOfGitLog() {
    let log = "\(sha)\u{0}Fix the thing\u{0}J-M\u{0}2026-11-30T10:00:00-07:00\n"
    let commit = ClipCommit(log: log, remote: "git@github.com:o/r.git")
    #expect(
      commit
        == ClipCommit(
          sha: sha, subject: "Fix the thing", author: "J-M", date: "2026-11-30T10:00:00-07:00", repository: "o/r"))
    #expect(commit?.url == "https://github.com/o/r/commit/\(sha)")
    #expect(commit?.reference == "o/r@0123456")
    #expect(ClipCommit(log: "", remote: nil) == nil)
  }

  @Test func linksTheCommitInMarkdown() {
    let commit = ClipCommit(sha: sha, subject: "Fix [it]", author: "J-M", date: nil, repository: "o/r")
    #expect(ClipMarkdown.commitLink(commit) == "[Fix \\[it\\] (o/r@0123456)](https://github.com/o/r/commit/\(sha))")
  }

  @Test func offersTheLinkOfACommitOfAGitHubRepository() {
    let commit = ClipCommit(sha: sha, subject: "Fix", author: "J-M", date: nil, repository: "o/r")
    let entry = ClipboardEntry(text: "0123456", date: date, commit: commit)
    #expect(ClipOptions.options(for: entry, html: nil).map(\.title) == ["Markdown link"])
    var local = commit
    local.repository = nil
    #expect(ClipOptions.options(for: ClipboardEntry(text: "0123456", date: date, commit: local), html: nil) == [])
  }

  @Test func linksThePageOfATextThenQuotesIt() {
    let page = ClipSource(title: "A page", url: "https://e.com/a")
    let entries = [ClipboardEntry(text: "Some text\nto quote", date: Date(), source: page)]
    #expect(
      ClipMarkdown.linkOrQuote(forText: "Some text\nto quote\n", in: entries)
        == "[A page](https://e.com/a)\n\n> Some text\n> to quote")
    #expect(ClipMarkdown.linkOrQuote(forText: "other", in: entries) == nil)
  }

  @Test func linkOrQuoteOfAPageURLIsItsLink() {
    let page = ClipSource(title: "A page", url: "https://e.com/a")
    let entries = [ClipboardEntry(text: "https://e.com/a", date: Date(), source: page)]
    #expect(ClipMarkdown.linkOrQuote(forText: "https://e.com/a", in: entries) == "[A page](https://e.com/a)")
  }
}
