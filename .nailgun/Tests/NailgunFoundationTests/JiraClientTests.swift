import Foundation
import Testing

@testable import NailgunFoundation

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

@Suite struct JiraClientTests {
  private let base = "https://x.atlassian.net"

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

    try client.transition("AB-1", to: "In Progress")

    let posted = jira.requests.last { $0.method == "POST" }?.body as? [String: [String: String]]
    #expect(posted == ["transition": ["id": "21"]])
    #expect(throws: JiraError.self) { try client.transition("AB-1", to: JiraClient.statusDone) }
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
        == "https://x.atlassian.net/rest/api/3/issue/ABC-1?fields=summary,status,assignee,issuetype")
  }

  @Test func issueRejectsAnInvalidKey() {
    let fake = FakeJira { _ in "{}" }
    #expect(throws: JiraError.self) { try fake.client().issue("../ABC-1") }
    #expect(fake.requests.isEmpty)
  }

  @Test func transitionsDecodeTheirScreenFields() throws {
    let jira = FakeJira { request in
      #expect(request.url.query == "expand=transitions.fields")
      return #"""
        {"transitions":[{"id":"31","name":"Close","to":{"name":"Done","statusCategory":{"key":"done"}},
        "fields":{"resolution":{"name":"Resolution","required":true,"schema":{"type":"resolution"},
        "allowedValues":[{"id":"1","name":"Fixed"},{"id":"2","name":"Won't do"}]},
        "components":{"name":"Components","required":false,"schema":{"type":"array"},"allowedValues":[{"id":"9","name":"API"}]}}}]}
        """#
    }
    let transition = try #require(try jira.client().transitions("AB-1").first)
    #expect(transition.name == "Close" && transition.to == "Done" && transition.category == "done")
    #expect(
      transition.fields == [
        JiraField(
          id: "components", name: "Components", required: false, options: [.init(id: "9", label: "API")], isArray: true),
        JiraField(
          id: "resolution", name: "Resolution", required: true,
          options: [.init(id: "1", label: "Fixed"), .init(id: "2", label: "Won't do")]),
      ])
  }

  @Test func transitionSendsTheFieldValues() throws {
    let jira = FakeJira { _ in "" }
    try jira.client().transition("AB-1", id: "31", fields: ["resolution": ["id": "1"]])
    let body = try #require(jira.requests.first?.body)
    #expect((body["transition"] as? [String: String]) == ["id": "31"])
    #expect((body["fields"] as? [String: [String: String]]) == ["resolution": ["id": "1"]])
  }

  @Test func childrenSearchesTheParent() throws {
    let jira = FakeJira { _ in #"{"issues":[{"key":"AB-2","fields":{"issuetype":{"name":"Story"}}}],"isLast":true}"# }
    let children = try jira.client().children(of: "AB-1")
    #expect(children.map(\.type) == ["Story"])
    #expect(jira.requests.first?.body?["jql"] as? String == "parent = AB-1 ORDER BY rank")
  }

  @Test func assignsToTheAccount() throws {
    let jira = FakeJira { request in request.url.path == "/rest/api/3/myself" ? #"{"accountId":"me"}"# : "" }
    let client = jira.client()
    try client.assign("AB-1", to: try client.myAccountId())
    #expect(jira.requests.last?.method == "PUT")
    #expect(jira.requests.last?.body?["accountId"] as? String == "me")
  }

  @Test func readsTheEnvironment() {
    let send: JiraClient.Send = { _, _, _, _ in Data() }
    let environment = ["JIRA_URL": base, "JIRA_USER": "me", "JIRA_API_TOKEN": "t"]
    #expect(JiraClient.fromEnvironment(environment, send: send)?.baseURL == base)
    #expect(JiraClient.fromEnvironment(["JIRA_URL": base], send: send) == nil)
  }

  @Test func decodesTheCategoryTypeAndAssigneeId() throws {
    let fake = FakeJira { _ in
      #"{"key":"AB-1","fields":{"status":{"name":"To Do","statusCategory":{"key":"new"}},"issuetype":{"name":"Epic"},"assignee":{"accountId":"a1"}}}"#
    }
    let issue = try fake.client().issue("AB-1")
    #expect(issue.statusCategory == "new" && issue.type == "Epic" && issue.assigneeAccountId == "a1")
  }
}
