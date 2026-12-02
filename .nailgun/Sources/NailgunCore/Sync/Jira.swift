import Foundation

/// A Jira issue, as returned by the search with its summary and status, and by `JiraClient.issue` with its assignee.
public struct JiraIssue: Equatable, Sendable, Decodable {
  public var key: String
  public var summary: String
  public var status: String
  /// Display name of its assignee, empty when unassigned or not asked.
  public var assignee: String

  public init(key: String, summary: String = "", status: String = "", assignee: String = "") {
    self.key = key
    self.summary = summary
    self.status = status
    self.assignee = assignee
  }

  private enum CodingKeys: String, CodingKey {
    case key, fields
  }

  private struct Fields: Decodable {
    var summary: String?
    var status: Named?
    var assignee: Person?
  }

  private struct Named: Decodable {
    var name: String?
  }

  private struct Person: Decodable {
    var displayName: String?
  }

  /// Decodes `{ key, fields: { summary, status: { name }, assignee: { displayName } } }`, the missing fields being
  /// empty.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fields = try container.decodeIfPresent(Fields.self, forKey: .fields)
    self.init(
      key: try container.decodeIfPresent(String.self, forKey: .key) ?? "", summary: fields?.summary ?? "",
      status: fields?.status?.name ?? "", assignee: fields?.assignee?.displayName ?? "")
  }
}

/// A transition available on a Jira issue, with the name and the category key of the status it leads to.
public struct JiraTransition: Equatable, Sendable, Decodable {
  public var id: String
  public var to: String
  public var category: String

  public init(id: String, to: String, category: String = "") {
    self.id = id
    self.to = to
    self.category = category
  }

  private enum CodingKeys: String, CodingKey {
    case id, to
  }

  private struct Status: Decodable {
    var name: String?
    var statusCategory: Category?
  }

  private struct Category: Decodable {
    var key: String?
  }

  /// Decodes `{ id, to: { name, statusCategory: { key } } }`, the missing fields being empty.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let status = try container.decodeIfPresent(Status.self, forKey: .to)
    self.init(
      id: try container.decodeIfPresent(String.self, forKey: .id) ?? "", to: status?.name ?? "",
      category: status?.statusCategory?.key ?? "")
  }
}

/// A transition of an issue requested from its reminders.
public struct JiraTransitionRequest: Equatable, Sendable {
  public var key: String
  public var target: String

  public init(key: String, target: String) {
    self.key = key
    self.target = target
  }
}

/// The reminder changes planned for the issues, the created and renamed ones keeping their issue URL for the logs.
public struct JiraReminderPlan: Equatable, Sendable {
  /// A reminder to create for an issue.
  public struct Created: Equatable, Sendable {
    public var title: String
    public var notes: String
    public var url: String

    public init(title: String, notes: String, url: String) {
      self.title = title
      self.notes = notes
      self.url = url
    }
  }

  /// A reminder to rename for an issue.
  public struct Renamed: Equatable, Sendable {
    public var id: String
    public var title: String
    public var url: String

    public init(id: String, title: String, url: String) {
      self.id = id
      self.title = title
      self.url = url
    }
  }

  public var create: [Created] = []
  /// Reminders to complete, with their new notes.
  public var complete: [ReminderUpdate] = []
  /// Reminders to reopen, with their new notes.
  public var reopen: [ReminderUpdate] = []
  public var rename: [Renamed] = []

  /// Returns whether there is nothing to change.
  public var isEmpty: Bool {
    return create.isEmpty && complete.isEmpty && reopen.isEmpty && rename.isEmpty
  }

  /// Returns the changes to apply to the reminders of `list`.
  public func changes(list: String) -> ReminderChanges {
    return ReminderChanges(
      list: list, create: create.map { NewReminder(title: $0.title, notes: $0.notes) }, complete: complete,
      reopen: reopen, rename: rename.map { ReminderUpdate(id: $0.id, title: $0.title) })
  }
}

/// Plans the sync of Jira issues to reminders, see `nailgun sync jira`.
///
/// Each reminder note starts with the marker and the issue URL, which identifies it, e.g.
/// `jira-reminders <https://example.atlassian.net/browse/ABC-1>`. Reminders without the marker are never changed.
public enum JiraReminders {
  public static let marker = "jira-reminders"
  /// Note line telling apart the reminders completed by the sync from those completed by me.
  public static let autoCompleted = marker + ": completed as the issue no longer matches"
  public static let statusDone = "Done"
  public static let statusInProgress = "In Progress"
  /// Suffix of a reminder title requesting to move its issue to In Progress.
  public static let inProgressSuffix = " p"
  /// Reminders turns hashtags in the notes into tags.
  public static let tag = "#jira"
  /// Reminders list used when no list is given and there is no default list, see `nailgun reminders`.
  public static let fallbackList = "Work"
  /// The unresolved issues assigned to me, except those in Inbox or Backlog not updated in the last 2 weeks.
  public static let defaultJQL =
    "assignee = currentUser() AND statusCategory != Done AND (status NOT IN (Inbox, Backlog) OR updated >= -2w)"

  /// Returns the query of the reminders the sync manages in `list`, the default list when empty.
  public static func query(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the transitions requested from the reminders of the matching issues: Done when all their reminders were
  /// completed by me, In Progress when an open reminder title ends with the in progress suffix.
  public static func planTransitions(
    baseURL: String, issues: [JiraIssue], reminders: [ReminderItem]
  ) -> [JiraTransitionRequest] {
    let byURL = remindersByURL(reminders)
    var requests: [JiraTransitionRequest] = []
    for issue in issues {
      guard let existing = byURL[issueURL(baseURL: baseURL, key: issue.key)], let first = existing.first else {
        continue
      }
      guard let open = existing.first(where: { !$0.completed }) else {
        if !isAutoCompleted(first.body) {
          requests.append(JiraTransitionRequest(key: issue.key, target: statusDone))
        }
        continue
      }
      if open.name.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(inProgressSuffix)
        && issue.status.lowercased() != statusInProgress.lowercased()
      {
        requests.append(JiraTransitionRequest(key: issue.key, target: statusInProgress))
      }
    }
    return requests
  }

  /// Returns the reminders to create, reopen or rename for the matching issues, and to complete for the issues no longer
  /// matching. The completed reminders of matching issues are reopened only when completed by the sync, the others are
  /// left to `planTransitions`.
  public static func plan(baseURL: String, issues: [JiraIssue], reminders: [ReminderItem]) -> JiraReminderPlan {
    let byURL = remindersByURL(reminders)
    var plan = JiraReminderPlan()
    var matching: Set<String> = []
    for issue in issues {
      let url = issueURL(baseURL: baseURL, key: issue.key)
      matching.insert(url)
      let title = reminderTitle(issue)
      guard let existing = byURL[url], let first = existing.first else {
        plan.create.append(.init(title: title, notes: "\(marker) <\(url)>\n\n\(tag)", url: url))
        continue
      }
      var target = first
      if let open = existing.first(where: { !$0.completed }) {
        target = open
      } else {
        guard isAutoCompleted(first.body) else {
          continue
        }
        plan.reopen.append(ReminderUpdate(id: first.id, notes: withoutAutoCompleted(first.body)))
      }
      if target.name != title {
        plan.rename.append(.init(id: target.id, title: title, url: url))
      }
    }
    for reminder in reminders where !reminder.completed {
      guard let url = noteURL(reminder.body), !matching.contains(url) else {
        continue
      }
      plan.complete.append(ReminderUpdate(id: reminder.id, notes: withAutoCompleted(reminder.body)))
    }
    return plan
  }

  /// Returns the reminders grouped by the issue URL of their note, ignoring those without one.
  static func remindersByURL(_ reminders: [ReminderItem]) -> [String: [ReminderItem]] {
    var byURL: [String: [ReminderItem]] = [:]
    for reminder in reminders {
      if let url = noteURL(reminder.body) {
        byURL[url, default: []].append(reminder)
      }
    }
    return byURL
  }

  /// Returns the lines of `body`, without their line breaks.
  private static func lines(_ body: String) -> [Substring] {
    return body.split(separator: "\n", omittingEmptySubsequences: false)
  }

  /// Returns whether the note says the reminder was completed by the sync.
  public static func isAutoCompleted(_ body: String) -> Bool {
    return lines(body).contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == autoCompleted }
  }

  /// Returns the note with the auto completed line appended.
  public static func withAutoCompleted(_ body: String) -> String {
    if isAutoCompleted(body) {
      return body
    }
    return trimmingTrailingNewlines(body) + "\n\n" + autoCompleted
  }

  /// Returns the note without the auto completed line.
  public static func withoutAutoCompleted(_ body: String) -> String {
    let kept = lines(body).filter { $0.trimmingCharacters(in: .whitespacesAndNewlines) != autoCompleted }
    return trimmingTrailingNewlines(kept.joined(separator: "\n"))
  }

  /// Returns `text` without its trailing line feeds.
  private static func trimmingTrailingNewlines(_ text: String) -> String {
    var text = Substring(text)
    while text.last == "\n" {
      text.removeLast()
    }
    return String(text)
  }

  /// Returns the browse URL of the issue.
  public static func issueURL(baseURL: String, key: String) -> String {
    return trimmingTrailingSlashes(baseURL) + "/browse/" + key
  }

  /// Returns `url` without its trailing slashes.
  static func trimmingTrailingSlashes(_ url: String) -> String {
    var url = Substring(url)
    while url.last == "/" {
      url.removeLast()
    }
    return String(url)
  }

  /// Returns the issue URL following the marker on the first line of the note, or nil when there is none.
  public static func noteURL(_ body: String) -> String? {
    let line = (lines(body).first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = /jira-reminders <(https:\/\/\S+\/browse\/[A-Z][A-Z0-9_]*-[0-9]+)>/
    guard let match = line.wholeMatch(of: pattern) else {
      return nil
    }
    return String(match.1)
  }

  /// Returns the reminder title of the issue, including its status.
  public static func reminderTitle(_ issue: JiraIssue) -> String {
    return "🎫 \(issue.key) [\(issue.status)]: \(issue.summary)"
  }

  /// Returns the transition leading to the `target` status, or nil when there is none. For Done, falls back to any
  /// transition leading to a status of the done category.
  public static func pickTransition(_ transitions: [JiraTransition], target: String) -> JiraTransition? {
    if let transition = transitions.first(where: { $0.to.lowercased() == target.lowercased() }) {
      return transition
    }
    guard target == statusDone else {
      return nil
    }
    return transitions.first { $0.category == "done" }
  }
}

/// An error of the Jira sync, with its message.
public struct JiraError: Error, CustomStringConvertible {
  public var description: String

  public init(_ description: String) {
    self.description = description
  }
}

/// Jira REST API client, sending its requests with `send`.
public struct JiraClient {
  /// Sends a request with its method, URL, headers and JSON body, and returns the response body, throwing on a status
  /// that is not 2xx, like `HTTP.request`.
  public typealias Send = (String, URL, [String: String], [String: Any]?) throws -> Data

  public static let keyringService = "jira"

  public let baseURL: String
  let email: String
  let token: String
  let send: Send

  public init(baseURL: String, email: String, token: String, send: @escaping Send) {
    self.baseURL = JiraReminders.trimmingTrailingSlashes(baseURL)
    self.email = email
    self.token = token
    self.send = send
  }

  /// Returns a client configured with the `url`, `username` and `password` entries of the `jira` keyring service,
  /// read with `get(service, account)`.
  public static func fromKeyring(
    get: (String, String) throws -> String, send: @escaping Send
  ) throws -> JiraClient {
    var values: [String: String] = [:]
    for name in ["url", "username", "password"] {
      let value: String
      do {
        value = try get(keyringService, name).trimmingCharacters(in: .whitespacesAndNewlines)
      } catch {
        throw JiraError("failed to read \"\(name)\" of the \"\(keyringService)\" keyring service: \(error)")
      }
      guard !value.isEmpty else {
        throw JiraError("\"\(name)\" of the \"\(keyringService)\" keyring service is empty")
      }
      values[name] = value
    }
    return JiraClient(baseURL: values["url"]!, email: values["username"]!, token: values["password"]!, send: send)
  }

  private struct SearchPage: Decodable {
    var issues: [JiraIssue]?
    var nextPageToken: String?
    var isLast: Bool?
  }

  private struct Transitions: Decodable {
    var transitions: [JiraTransition]?
  }

  /// Returns all the issues matching the JQL query, following the pagination.
  public func search(_ jql: String) throws -> [JiraIssue] {
    var issues: [JiraIssue] = []
    var token = ""
    while true {
      var body: [String: Any] = ["jql": jql, "fields": ["summary", "status"], "maxResults": 100]
      if !token.isEmpty {
        body["nextPageToken"] = token
      }
      let page = try request("POST", "/rest/api/3/search/jql", body: body, as: SearchPage.self)
      issues += page.issues ?? []
      guard page.isLast != true, let next = page.nextPageToken, !next.isEmpty else {
        return issues
      }
      token = next
    }
  }

  /// Returns the issue with `key`, e.g. `ABC-123`, with its summary, status and assignee.
  public func issue(_ key: String) throws -> JiraIssue {
    guard key.wholeMatch(of: /[A-Z][A-Z0-9_]+-[0-9]+/) != nil else {
      throw JiraError("invalid issue key \(key)")
    }
    return try request("GET", "/rest/api/3/issue/\(key)?fields=summary,status,assignee", as: JiraIssue.self)
  }

  /// Moves the issue to the `target` status with the first available transition leading to it.
  public func transition(_ key: String, to target: String) throws {
    let path = "/rest/api/3/issue/\(key)/transitions"
    let transitions = try request("GET", path, as: Transitions.self).transitions ?? []
    guard let transition = JiraReminders.pickTransition(transitions, target: target) else {
      throw JiraError("no transition to \"\(target)\" among \(transitions.count) available")
    }
    try send(method: "POST", path: path, body: ["transition": ["id": transition.id]])
  }

  /// Sends the request and decodes its JSON response.
  private func request<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil, as type: T.Type)
    throws -> T
  {
    let data = try send(method: method, path: path, body: body)
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw JiraError("failed to parse the response of \(path): \(error)")
    }
  }

  /// Sends the request with the basic authentication, and returns the response body.
  @discardableResult
  private func send(method: String, path: String, body: [String: Any]?) throws -> Data {
    guard let url = URL(string: baseURL + path) else {
      throw JiraError("invalid URL \(baseURL + path)")
    }
    let authorization = "Basic " + Data("\(email):\(token)".utf8).base64EncodedString()
    do {
      return try send(method, url, ["Authorization": authorization], body)
    } catch {
      throw JiraError("\(method) \(path): \(error)")
    }
  }
}
