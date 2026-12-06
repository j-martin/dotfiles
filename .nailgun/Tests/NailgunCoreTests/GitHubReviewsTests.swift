import Foundation
import Testing

@testable import NailgunCore

@Suite struct GitHubReviewsTests {
  @Test(
    arguments: [
      ("github-review-reminders <https://github.com/o/r/pull/1>\n\nby a", "https://github.com/o/r/pull/1"),
      ("github-review-reminders <https://github.com/o/r/pull/1>", "https://github.com/o/r/pull/1"),
      ("https://github.com/o/r/pull/1", ""),
      ("github-review-reminders <https://github.com/o/r/issues/1>", ""),
      ("github-review-reminders <https://github.com/o/r/pull/1/files>", ""),
      ("see github-review-reminders <https://github.com/o/r/pull/1>", ""),
      ("", ""),
    ])
  func noteURLReturnsTheMarkedPullRequestOfTheFirstLine(body: String, expected: String) {
    #expect(GitHubReviews.noteURL(body) == expected)
  }

  @Test func planCreatesReopensAndCompletesTheReminders() {
    let requested = (1...3).map {
      PullRequest(url: "https://github.com/o/r/pull/\($0)", title: "Fix", number: 1, repository: "o/r", author: "a")
    }
    let reminders = [
      ReminderItem(
        id: "open", name: "", body: "github-review-reminders <https://github.com/o/r/pull/2>\n\nby a",
        completed: false),
      ReminderItem(
        id: "done", name: "", body: "github-review-reminders <https://github.com/o/r/pull/3>", completed: true),
      ReminderItem(
        id: "stale", name: "", body: "github-review-reminders <https://github.com/o/r/pull/4>", completed: false),
      ReminderItem(
        id: "stale-done", name: "", body: "github-review-reminders <https://github.com/o/r/pull/5>", completed: true),
    ]

    let changes = GitHubReviews.plan(requested: requested, reminders: reminders)

    #expect(
      changes.create == [
        NewReminder(
          title: "👀 Review o/r#1: Fix",
          notes: "github-review-reminders <https://github.com/o/r/pull/1>\n\nby a\n\n#github")
      ])
    #expect(changes.reopen == [ReminderUpdate(id: "done")])
    #expect(changes.complete == [ReminderUpdate(id: "stale")])
  }

  @Test func ignoredReposQualifiersSkipsTheEmptyRepositories() {
    #expect(GitHubReviews.ignoredReposQualifiers(" o/a, ,o/b") == ["-repo:o/a", "-repo:o/b"])
  }

  @Test func searchQueryJoinsTheTermsAndExcludesTheIgnoredRepositories() {
    #expect(
      GitHubReviews.searchQuery(query: " is:pr  is:open ", ignoredRepositories: "o/a") == "is:pr is:open -repo:o/a")
  }

  @Test func searchReadsThePullRequestsOfEveryPage() throws {
    let page1 =
      #"{"items":[{"html_url":"https://github.com/o/r/pull/1","title":"A","number":1,"#
      + #""repository_url":"https://api.github.com/repos/o/r","user":{"login":"jane"}}]}"#
    let page2 =
      #"{"items":[{"html_url":"https://github.com/o/s/pull/2","title":"B","number":2,"#
      + #""repository_url":"https://api.github.com/repos/o/s","user":null}]}"#
    let requests = Concurrent.Locked<[String]>([])
    let api = GitHubAPI(token: "t") { method, url, _, _ in
      requests.withLock { $0.append(method + " " + url.absoluteString) }
      if url.absoluteString.contains("page=2") {
        return (Data(page2.utf8), nil)
      }
      return (Data(page1.utf8), #"<https://api.github.com/search/issues?q=x&page=2>; rel="next""#)
    }
    let found = try GitHubReviews.search(api, query: "is:pr is:open", ignoredRepositories: "o/z")
    #expect(
      found == [
        PullRequest(url: "https://github.com/o/r/pull/1", title: "A", number: 1, repository: "o/r", author: "jane"),
        PullRequest(url: "https://github.com/o/s/pull/2", title: "B", number: 2, repository: "o/s", author: ""),
      ])
    #expect(
      requests.withLock { $0 } == [
        "GET https://api.github.com/search/issues?q=is:pr%20is:open%20-repo:o/z&per_page=100",
        "GET https://api.github.com/search/issues?q=x&page=2",
      ])
  }

  @Test func addsTheSpaceLineAfterTheFirstLine() {
    let body = "github-review-reminders <https://github.com/o/r/pull/1>\n\nby a\n\n#github"
    #expect(
      GitHubReviews.notes(body, space: "~/src/spaces/x")
        == "github-review-reminders <https://github.com/o/r/pull/1>\nspace: ~/src/spaces/x\n\nby a\n\n#github")
  }

  @Test func removesTheSpaceLineWhenTheSpaceIsGone() {
    let body = "github-review-reminders <https://github.com/o/r/pull/1>\nspace: ~/src/spaces/x\n\nby a"
    #expect(GitHubReviews.notes(body, space: nil) == "github-review-reminders <https://github.com/o/r/pull/1>\n\nby a")
  }

  @Test func updatesOnlyTheOpenRemindersWhoseSpaceChanged() {
    let url = "https://github.com/o/r/pull/1"
    let marked = "github-review-reminders <\(url)>\nspace: ~/s/a\n\nby a"
    let reminders = [
      ReminderItem(id: "same", name: "", body: marked, completed: false),
      ReminderItem(id: "done", name: "", body: "github-review-reminders <\(url)>", completed: true),
      ReminderItem(id: "new", name: "", body: "github-review-reminders <\(url)>", completed: false),
      ReminderItem(id: "other", name: "", body: "mine", completed: false),
    ]
    let updates = GitHubReviews.spaceUpdates(reminders) { _ in "~/s/a" }
    #expect(updates == [ReminderUpdate(id: "new", notes: "github-review-reminders <\(url)>\nspace: ~/s/a")])
  }

  @Test func roundTripsTheNewRequestLine() throws {
    let pullRequest = PullRequest(
      url: "https://github.com/o/r/pull/1", title: "Fix\tit", number: 1, repository: "o/r", author: "a")
    let parsed = try #require(GitHubReviews.newRequest(in: GitHubReviews.newRequestLine(pullRequest)))
    #expect(parsed.url == pullRequest.url)
    #expect(parsed.title == "o/r#1 Fix it")
  }
}
