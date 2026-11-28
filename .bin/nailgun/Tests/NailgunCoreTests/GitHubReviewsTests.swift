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

  @Test func searchArgumentsSplitTheQueryAndExcludeTheIgnoredRepositories() {
    #expect(
      GitHubReviews.searchArguments(query: " is:pr  is:open ", ignoredRepositories: "o/a") == [
        "search", "prs", "--limit", "200", "--json", "url,title,number,repository,author", "--", "is:pr", "is:open",
        "-repo:o/a",
      ])
  }
}
