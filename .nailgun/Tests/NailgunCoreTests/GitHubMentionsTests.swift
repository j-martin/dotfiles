import Foundation
import Testing

@testable import NailgunCore

private let pullRequest = PullRequest(
  url: "https://github.com/o/r/pull/1", title: "Fix", number: 1, repository: "o/r", author: "a")
private let since = Date(timeIntervalSince1970: 1000)

private func comment(_ id: Int, by author: String, _ body: String, at time: Double, bot: Bool = false)
  -> PullRequestComment
{
  return PullRequestComment(
    url: "https://github.com/o/r/pull/1#issuecomment-\(id)", author: author, isBot: bot, body: body,
    createdAt: Date(timeIntervalSince1970: time))
}

private func mentions(_ comments: [PullRequestComment], isOpen: Bool = true) -> [Mention] {
  return GitHubMentions.mentions(
    in: [MentioningPullRequest(pullRequest: pullRequest, isOpen: isOpen, comments: comments)], login: "me",
    since: since)
}

@Suite struct GitHubMentionsTests {
  @Test(
    arguments: [
      ("@me can you look?", true),
      ("cc @ME", true),
      ("thanks @me.", true),
      ("@meow can you look?", false),
      ("mail me@me.com", false),
      ("> @me can you look?\nsure", false),
      ("@team/me", false),
      ("no mention", false),
    ])
  func mentionsFindsTheLogin(body: String, expected: Bool) {
    #expect(GitHubMentions.mentions(body, login: "me") == expected)
  }

  @Test func mentionsKeepsTheCommentsOfOthers() {
    let found = mentions([comment(1, by: "b", "@me look", at: 2000), comment(2, by: "me", "@me note", at: 2100)])
    #expect(found.map(\.comment.url) == ["https://github.com/o/r/pull/1#issuecomment-1"])
  }

  @Test func mentionsSkipsBotsAndOldComments() {
    let found = mentions([
      comment(1, by: "rabbit", "@me look", at: 2000, bot: true), comment(2, by: "b", "@me", at: 10),
    ])
    #expect(found.isEmpty)
  }

  @Test func mentionIsDoneOnceTheUserReplied() {
    let found = mentions([
      comment(1, by: "b", "@me look", at: 2000), comment(2, by: "me", "done", at: 2100),
      comment(3, by: "b", "@me again", at: 2200),
    ])
    #expect(found.map(\.isDone) == [true, false])
  }

  @Test func mentionIsDoneOnceThePullRequestIsClosed() {
    #expect(mentions([comment(1, by: "b", "@me look", at: 2000)], isOpen: false).map(\.isDone) == [true])
  }

  @Test func planCreatesOneReminderPerCommentOnce() {
    let found = mentions([comment(1, by: "b", "@me look", at: 2000), comment(2, by: "c", "@me too", at: 2100)])
    let reminders = [
      ReminderItem(
        id: "done", name: "", body: "github-mention-reminders <https://github.com/o/r/pull/1#issuecomment-2>",
        completed: true)
    ]
    let changes = GitHubMentions.plan(mentions: found, reminders: reminders)
    #expect(
      changes.create == [
        NewReminder(
          title: "💬 @b mentioned you on o/r#1: Fix",
          notes:
            "github-mention-reminders <https://github.com/o/r/pull/1#issuecomment-1>\n\n@me look\n\nhttps://github.com/o/r/pull/1\n\n#github"
        )
      ])
  }

  @Test func planCompletesTheRemindersOfTheMentionsDone() {
    let found = mentions([comment(1, by: "b", "@me look", at: 2000), comment(2, by: "me", "done", at: 2100)])
    let reminders = [
      ReminderItem(
        id: "open", name: "", body: "github-mention-reminders <https://github.com/o/r/pull/1#issuecomment-1>",
        completed: false)
    ]
    let changes = GitHubMentions.plan(mentions: found, reminders: reminders)
    #expect(changes.create == [])
    #expect(changes.complete == [ReminderUpdate(id: "open")])
  }

  @Test func searchQueryExcludesTheIgnoredRepositories() {
    #expect(
      GitHubMentions.searchQuery(since: Date(timeIntervalSince1970: 0), ignoredRepositories: "o/x")
        == "is:pr mentions:@me updated:>=1970-01-01 -repo:o/x")
  }

  @Test func decodeReadsTheCommentsReviewsAndReviewComments() throws {
    let json = """
      {"data": {"viewer": {"login": "me"}, "search": {"nodes": [{},
        {"url": "https://github.com/o/r/pull/1", "title": "Fix", "number": 1, "state": "OPEN",
         "repository": {"nameWithOwner": "o/r"}, "author": {"login": "a"},
         "comments": {"nodes": [{"url": "c1", "body": "@me", "createdAt": "2026-12-07T18:03:07Z",
           "author": {"login": "rabbit", "__typename": "Bot"}}]},
         "reviews": {"nodes": [{"url": "r1", "body": "", "createdAt": "2026-12-07T18:04:07Z", "author": null,
           "comments": {"nodes": [{"url": "rc1", "body": "@me here", "createdAt": "2026-12-07T18:04:07Z",
             "author": {"login": "b", "__typename": "User"}}]}}]}}]}}}
      """
    let (login, pullRequests) = try GitHubMentions.decode(Data(json.utf8))
    #expect(login == "me")
    #expect(pullRequests.count == 1)
    #expect(pullRequests.first?.comments.map(\.url) == ["c1", "r1", "rc1"])
    #expect(pullRequests.first?.comments.map(\.isBot) == [true, false, false])
  }

  @Test(
    arguments: [
      (
        "github-mention-reminders <https://github.com/o/r/pull/1#issuecomment-1>\n\nx",
        "https://github.com/o/r/pull/1#issuecomment-1"
      ),
      ("github-review-reminders <https://github.com/o/r/pull/1>", ""),
    ])
  func noteURLReturnsTheMarkedComment(body: String, expected: String) {
    #expect(GitHubMentions.noteURL(body) == expected)
  }
}
