import Foundation
import Testing

@testable import NailgunCore

private func own(
  _ number: Int, decision: String? = nil, reviews: [PullRequestReview] = [], isDraft: Bool = false
) -> OwnPullRequest {
  return OwnPullRequest(
    pullRequest: PullRequest(
      url: "https://github.com/o/r/pull/\(number)", title: "Fix", number: number, repository: "o/r", author: "me"),
    isDraft: isDraft, reviewDecision: decision, reviews: reviews)
}

private func reminder(_ id: String, _ number: Int, _ action: String, completed: Bool = false) -> ReminderItem {
  return ReminderItem(
    id: id, name: "", body: "github-pr-reminders <https://github.com/o/r/pull/\(number)> \(action)\n\n#github",
    completed: completed)
}

@Suite struct GitHubOwnPullRequestsTests {
  @Test func approvedPullRequestIsToMerge() {
    #expect(GitHubOwnPullRequests.action(own(1, decision: "APPROVED")) == .merge)
  }

  @Test func approvedDraftHasNothingToDo() {
    #expect(GitHubOwnPullRequests.action(own(1, decision: "APPROVED", isDraft: true)) == nil)
  }

  @Test func changesRequestedAreToAddress() {
    #expect(GitHubOwnPullRequests.action(own(1, decision: "CHANGES_REQUESTED")) == .address)
  }

  @Test func commentsWithoutApprovalAreToAddress() {
    let reviewed = own(1, decision: "REVIEW_REQUIRED", reviews: [PullRequestReview(state: "COMMENTED", author: "b")])
    #expect(GitHubOwnPullRequests.action(reviewed) == .address)
  }

  @Test func ownAndBotReviewsAreIgnored() {
    let reviewed = own(
      1, decision: "REVIEW_REQUIRED",
      reviews: [
        PullRequestReview(state: "COMMENTED", author: "me"),
        PullRequestReview(state: "COMMENTED", author: "rabbit", isBot: true),
      ])
    #expect(GitHubOwnPullRequests.action(reviewed) == nil)
  }

  @Test func approvalWithoutRequiredReviewIsToMerge() {
    #expect(
      GitHubOwnPullRequests.action(own(1, reviews: [PullRequestReview(state: "APPROVED", author: "b")])) == .merge)
  }

  @Test func unreviewedPullRequestHasNothingToDo() {
    #expect(GitHubOwnPullRequests.action(own(1, decision: "REVIEW_REQUIRED")) == nil)
  }

  @Test(
    arguments: [
      ("github-pr-reminders <https://github.com/o/r/pull/1> merge\n\n#github", "https://github.com/o/r/pull/1 merge"),
      ("github-pr-reminders <https://github.com/o/r/pull/1> address", "https://github.com/o/r/pull/1 address"),
      ("github-pr-reminders <https://github.com/o/r/pull/1>", nil),
      ("github-pr-reminders <https://github.com/o/r/pull/1> review", nil),
      ("see github-pr-reminders <https://github.com/o/r/pull/1> merge", nil),
    ])
  func noteKeyReadsTheFirstLine(body: String, expected: String?) {
    let key = GitHubOwnPullRequests.noteKey(body).map { $0.url + " " + $0.action.rawValue }
    #expect(key == expected)
  }

  @Test func planCreatesTheMissingReminders() {
    let changes = GitHubOwnPullRequests.plan(pullRequests: [own(1, decision: "APPROVED")], reminders: [])
    #expect(
      changes.create == [
        NewReminder(
          title: "🚀 Merge o/r#1: Fix #github", notes: "github-pr-reminders <https://github.com/o/r/pull/1> merge")
      ])
  }

  @Test func planNeverCreatesACompletedReminderAgain() {
    let changes = GitHubOwnPullRequests.plan(
      pullRequests: [own(1, decision: "CHANGES_REQUESTED")],
      reminders: [reminder("done", 1, "address", completed: true)])
    #expect(changes.create == [])
  }

  @Test func planCompletesTheRemindersOfMergedOrClosedPullRequests() {
    let changes = GitHubOwnPullRequests.plan(
      pullRequests: [own(1, decision: "APPROVED")],
      reminders: [
        reminder("open", 1, "merge"), reminder("gone", 2, "merge"), reminder("old", 3, "address", completed: true),
      ])
    #expect(changes.complete == [ReminderUpdate(id: "gone")])
  }

  @Test func planMovesFromAddressingToMerging() {
    let changes = GitHubOwnPullRequests.plan(
      pullRequests: [own(1, decision: "APPROVED")], reminders: [reminder("address", 1, "address")])
    #expect(changes.complete == [ReminderUpdate(id: "address")])
    #expect(changes.create?.map(\.title) == ["🚀 Merge o/r#1: Fix #github"])
  }

  @Test func searchQueryExcludesTheIgnoredRepositories() {
    #expect(
      GitHubOwnPullRequests.searchQuery(ignoredRepositories: "o/a")
        == "is:pr is:open archived:false author:@me -repo:o/a")
  }

  @Test func decodeReadsThePullRequestsAndTheirReviews() throws {
    let answer = #"""
      {"data":{"search":{"nodes":[{},{"url":"https://github.com/o/r/pull/1","title":"Fix","number":1,
      "isDraft":false,"reviewDecision":null,"repository":{"nameWithOwner":"o/r"},"author":{"login":"me"},
      "latestReviews":{"nodes":[{"state":"APPROVED","author":{"login":"b","__typename":"User"}},
      {"state":"COMMENTED","author":{"login":"rabbit","__typename":"Bot"}},{"state":"COMMENTED","author":null}]}}]}}}
      """#
    let found = try GitHubOwnPullRequests.decode(Data(answer.utf8))
    #expect(
      found == [
        OwnPullRequest(
          pullRequest: PullRequest(
            url: "https://github.com/o/r/pull/1", title: "Fix", number: 1, repository: "o/r", author: "me"),
          isDraft: false, reviewDecision: nil,
          reviews: [
            PullRequestReview(state: "APPROVED", author: "b"),
            PullRequestReview(state: "COMMENTED", author: "rabbit", isBot: true),
            PullRequestReview(state: "COMMENTED", author: ""),
          ])
      ])
  }
}
