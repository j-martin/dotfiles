import Foundation
import Testing

@testable import NailgunCore

/// Answers the Jira requests with `handler`, recording them.
private final class FakeJira {
  struct Request {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: [String: Any]?
  }

  var requests: [Request] = []
  let handler: (Request) throws -> String

  init(_ handler: @escaping (Request) throws -> String) {
    self.handler = handler
  }

  /// Returns the client sending its requests to this fake.
  func client(baseURL: String = "https://x.atlassian.net", email: String = "", token: String = "") -> JiraClient {
    return JiraClient(baseURL: baseURL, email: email, token: token) { method, url, headers, body in
      let request = Request(method: method, url: url, headers: headers, body: body)
      self.requests.append(request)
      return Data(try self.handler(request).utf8)
    }
  }
}

@Suite struct JiraTests {
  private let base = "https://x.atlassian.net"
  private let autoCompleted = JiraReminders.autoCompleted

  /// Returns an issue with the `Fix` summary.
  private func issue(_ key: String, _ status: String) -> JiraIssue {
    return JiraIssue(key: key, summary: "Fix", status: status)
  }

  /// Returns a reminder.
  private func reminder(_ id: String = "", _ name: String = "", _ body: String, completed: Bool = false)
    -> ReminderItem
  {
    return ReminderItem(id: id, name: name, body: body, completed: completed)
  }

  @Test(arguments: [
    ("jira-reminders <https://x.atlassian.net/browse/AB-1>\n\n#jira", "https://x.atlassian.net/browse/AB-1"),
    ("jira-reminders <https://x.atlassian.net/browse/AB2_C-12>", "https://x.atlassian.net/browse/AB2_C-12"),
    ("https://x.atlassian.net/browse/AB-1", nil),
    ("jira-reminders <https://x.atlassian.net/browse/ab-1>", nil),
    ("jira-reminders <https://x.atlassian.net/projects/AB>", nil),
    ("see jira-reminders <https://x.atlassian.net/browse/AB-1>", nil),
    ("", nil),
  ])
  func noteURLReadsTheIssueUrlAfterTheMarker(body: String, url: String?) {
    #expect(JiraReminders.noteURL(body) == url)
  }

  @Test func planCreatesReopensCompletesAndRenames() {
    let issues = ["AB-1", "AB-2", "AB-3", "AB-6", "AB-7"].map { issue($0, "In Progress") }
    let reminders = [
      reminder("open", "🎫 AB-2 [In Progress]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-2>\n\n#jira"),
      reminder(
        "auto-done", "🎫 AB-3 [In Progress]: Fix",
        "jira-reminders <https://x.atlassian.net/browse/AB-3>\n\n" + autoCompleted, completed: true),
      reminder("moved", "🎫 AB-6 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-6>"),
      reminder(
        "user-done", "🎫 AB-7 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-7>", completed: true),
      reminder("stale", "", "jira-reminders <https://x.atlassian.net/browse/AB-4>\n\n#jira"),
      reminder("stale-done", "", "jira-reminders <https://x.atlassian.net/browse/AB-5>", completed: true),
    ]

    let plan = JiraReminders.plan(baseURL: base + "/", issues: issues, reminders: reminders)

    #expect(
      plan.create == [
        .init(
          title: "🎫 AB-1 [In Progress]: Fix", notes: "jira-reminders <https://x.atlassian.net/browse/AB-1>\n\n#jira",
          url: "https://x.atlassian.net/browse/AB-1")
      ])
    #expect(
      plan.reopen == [ReminderUpdate(id: "auto-done", notes: "jira-reminders <https://x.atlassian.net/browse/AB-3>")])
    #expect(
      plan.complete == [
        ReminderUpdate(
          id: "stale", notes: "jira-reminders <https://x.atlassian.net/browse/AB-4>\n\n#jira\n\n" + autoCompleted)
      ])
    #expect(
      plan.rename == [
        .init(id: "moved", title: "🎫 AB-6 [In Progress]: Fix", url: "https://x.atlassian.net/browse/AB-6")
      ])
  }

  @Test func planTransitionsRequestsDoneAndInProgress() {
    let issues = [
      issue("AB-1", "To Do"), issue("AB-2", "To Do"), issue("AB-3", "To Do"), issue("AB-4", "In Progress"),
      issue("AB-5", "To Do"), issue("AB-6", "To Do"),
    ]
    let reminders = [
      reminder("", "🎫 AB-1 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-1>", completed: true),
      reminder(
        "", "🎫 AB-2 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-2>\n\n" + autoCompleted,
        completed: true),
      reminder("", "🎫 AB-3 [To Do]: Fix p ", "jira-reminders <https://x.atlassian.net/browse/AB-3>"),
      reminder("", "🎫 AB-4 [In Progress]: Fix p", "jira-reminders <https://x.atlassian.net/browse/AB-4>"),
      reminder("", "🎫 AB-5 [To Do]: Fix map", "jira-reminders <https://x.atlassian.net/browse/AB-5>"),
      reminder("", "🎫 AB-9 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-9>", completed: true),
    ]

    let requests = JiraReminders.planTransitions(baseURL: base, issues: issues, reminders: reminders)

    #expect(
      requests == [
        JiraTransitionRequest(key: "AB-1", target: JiraReminders.statusDone),
        JiraTransitionRequest(key: "AB-3", target: JiraReminders.statusInProgress),
      ])
  }

  @Test func withoutAutoCompletedRevertsWithAutoCompleted() {
    let body = "jira-reminders <https://x.atlassian.net/browse/AB-1>\n\n#jira"
    #expect(JiraReminders.withoutAutoCompleted(JiraReminders.withAutoCompleted(body)) == body)
  }

  @Test func pickTransitionPrefersTheNameThenTheDoneCategory() {
    let transitions = [
      JiraTransition(id: "1", to: "In progress", category: "indeterminate"),
      JiraTransition(id: "2", to: "Won't Do", category: "done"),
      JiraTransition(id: "3", to: "Done", category: "done"),
    ]
    #expect(JiraReminders.pickTransition(transitions, target: JiraReminders.statusInProgress)?.id == "1")
    #expect(JiraReminders.pickTransition(transitions, target: JiraReminders.statusDone)?.id == "3")
    #expect(JiraReminders.pickTransition(Array(transitions[..<2]), target: JiraReminders.statusDone)?.id == "2")
    #expect(JiraReminders.pickTransition(Array(transitions[1...]), target: JiraReminders.statusInProgress) == nil)
  }

  @Test func transitionPostsTheTransitionLeadingToTheTarget() throws {
    let jira = FakeJira { request in
      guard request.url.path == "/rest/api/3/issue/AB-1/transitions" else {
        throw JiraError("not found")
      }
      if request.method == "GET" {
        return #"{"transitions":[{"id":"11","to":{"name":"To Do"}},{"id":"21","to":{"name":"In Progress"}}]}"#
      }
      return ""
    }
    let client = jira.client()

    try client.transition("AB-1", to: JiraReminders.statusInProgress)

    let posted = jira.requests.last { $0.method == "POST" }?.body as? [String: [String: String]]
    #expect(posted == ["transition": ["id": "21"]])
    #expect(throws: JiraError.self) { try client.transition("AB-1", to: JiraReminders.statusDone) }
  }

  @Test func searchFollowsThePagination() throws {
    let jira = FakeJira { request in
      guard request.headers["Authorization"] == "Basic " + Data("me@x:secret".utf8).base64EncodedString(),
        request.url.path == "/rest/api/3/search/jql"
      else {
        throw JiraError("unauthorized")
      }
      if request.body?["nextPageToken"] == nil {
        return #"{"issues":[{"key":"AB-1"}],"nextPageToken":"p2"}"#
      }
      return #"{"issues":[{"key":"AB-2"}],"isLast":true}"#
    }

    let issues = try jira.client(email: "me@x", token: "secret").search("assignee = currentUser()")

    #expect(issues.map(\.key) == ["AB-1", "AB-2"])
    #expect(jira.requests.map { $0.body?["nextPageToken"] as? String } == [nil, "p2"])
  }

  @Test func searchDecodesTheSummaryAndStatus() throws {
    let jira = FakeJira { _ in
      #"{"issues":[{"key":"AB-1","fields":{"summary":"Fix","status":{"name":"To Do"}}}],"isLast":true}"#
    }
    #expect(try jira.client().search("x") == [JiraIssue(key: "AB-1", summary: "Fix", status: "To Do")])
  }

  @Test func searchThrowsWhenTheRequestFails() {
    let jira = FakeJira { _ in throw JiraError("nope") }
    #expect(throws: JiraError.self) { try jira.client().search("x") }
  }

  @Test func fromKeyringTrimsTheValuesAndRequiresThemAll() throws {
    var secrets = ["url": base + "/", "username": "me@x", "password": "secret\n"]
    let get = { (service: String, account: String) throws -> String in
      guard service == "jira" else {
        throw JiraError("unknown service")
      }
      return secrets[account] ?? ""
    }
    let send: JiraClient.Send = { _, _, _, _ in Data() }

    let client = try JiraClient.fromKeyring(get: get, send: send)
    #expect(client.baseURL == base && client.email == "me@x" && client.token == "secret")

    secrets["password"] = nil
    #expect(throws: JiraError.self) { try JiraClient.fromKeyring(get: get, send: send) }
  }

  @Test func issueGetsTheSummaryStatusAndAssigneeOfAKey() throws {
    let fake = FakeJira { _ in
      #"{"key":"ABC-1","fields":{"summary":"Fix","status":{"name":"Done"},"assignee":{"displayName":"Someone"}}}"#
    }
    let issue = try fake.client().issue("ABC-1")
    #expect(issue == JiraIssue(key: "ABC-1", summary: "Fix", status: "Done", assignee: "Someone"))
    #expect(fake.requests.first?.method == "GET")
    #expect(
      fake.requests.first?.url.absoluteString
        == "https://x.atlassian.net/rest/api/3/issue/ABC-1?fields=summary,status,assignee")
  }

  @Test func issueRejectsAnInvalidKey() {
    let fake = FakeJira { _ in "{}" }
    #expect(throws: JiraError.self) { try fake.client().issue("../ABC-1") }
    #expect(fake.requests.isEmpty)
  }
}
