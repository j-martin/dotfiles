import Foundation

/// A Jira issue: its summary, status (with its category) and type, and its assignee when asked.
public struct JiraIssue: Equatable, Sendable, Decodable {
  public var key: String
  public var summary: String
  public var status: String
  /// Display name of its assignee, empty when unassigned or not asked.
  public var assignee: String
  /// The key of its status category: `new`, `indeterminate` or `done`, empty when not asked.
  public var statusCategory: String
  /// Its issue type, e.g. `Epic`, empty when not asked.
  public var type: String
  /// The account id of its assignee, empty when unassigned or not asked.
  public var assigneeAccountId: String

  public init(
    key: String, summary: String = "", status: String = "", assignee: String = "", statusCategory: String = "",
    type: String = "", assigneeAccountId: String = ""
  ) {
    self.key = key
    self.summary = summary
    self.status = status
    self.assignee = assignee
    self.statusCategory = statusCategory
    self.type = type
    self.assigneeAccountId = assigneeAccountId
  }

  private enum CodingKeys: String, CodingKey {
    case key, fields
  }

  private struct Fields: Decodable {
    var summary: String?
    var status: Status?
    var assignee: Person?
    var issuetype: Named?
  }

  private struct Status: Decodable {
    var name: String?
    var statusCategory: Category?
  }

  private struct Category: Decodable {
    var key: String?
  }

  private struct Named: Decodable {
    var name: String?
  }

  private struct Person: Decodable {
    var displayName: String?
    var accountId: String?
  }

  /// Decodes `{ key, fields: { summary, status: { name, statusCategory }, assignee, issuetype } }`, the missing fields
  /// being empty.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fields = try container.decodeIfPresent(Fields.self, forKey: .fields)
    self.init(
      key: try container.decodeIfPresent(String.self, forKey: .key) ?? "", summary: fields?.summary ?? "",
      status: fields?.status?.name ?? "", assignee: fields?.assignee?.displayName ?? "",
      statusCategory: fields?.status?.statusCategory?.key ?? "", type: fields?.issuetype?.name ?? "",
      assigneeAccountId: fields?.assignee?.accountId ?? "")
  }
}

/// A field of a transition's screen, with its allowed values when it has a fixed set.
public struct JiraField: Equatable, Sendable {
  /// An allowed value: its id and what it shows.
  public struct Option: Equatable, Sendable, Codable {
    public var id: String
    public var label: String

    public init(id: String, label: String) {
      self.id = id
      self.label = label
    }
  }

  /// The field id, e.g. `resolution` or `customfield_10010`.
  public var id: String
  public var name: String
  public var required: Bool
  public var options: [Option]
  /// Whether it takes a list (`schema.type` `array`).
  public var isArray: Bool

  public init(id: String, name: String, required: Bool, options: [Option] = [], isArray: Bool = false) {
    self.id = id
    self.name = name
    self.required = required
    self.options = options
    self.isArray = isArray
  }
}

/// A field as Jira describes it in a transition's screen or an issue's edit metadata.
struct JiraRawField: Decodable {
  var name: String?
  var required: Bool?
  var schema: Schema?
  var allowedValues: [Value]?

  struct Schema: Decodable {
    var type: String?
  }

  struct Value: Decodable {
    var id: String?
    var name: String?
    var value: String?
    var displayName: String?
    var accountId: String?
  }

  /// Returns the fields of `raw`, by id, sorted by name.
  static func fields(_ raw: [String: JiraRawField]) -> [JiraField] {
    return raw.map { id, field in
      JiraField(
        id: id, name: field.name ?? id, required: field.required ?? false,
        options: (field.allowedValues ?? []).compactMap { value in
          guard let id = value.id ?? value.accountId else {
            return nil
          }
          return JiraField.Option(id: id, label: value.name ?? value.value ?? value.displayName ?? id)
        }, isArray: field.schema?.type == "array")
    }.sorted { $0.name < $1.name }
  }
}

/// A transition available on a Jira issue, with the name and the category key of the status it leads to, and the
/// fields of its screen when asked.
public struct JiraTransition: Equatable, Sendable, Decodable {
  public var id: String
  public var to: String
  public var category: String
  /// The transition's own name, e.g. `Start progress`.
  public var name: String
  public var fields: [JiraField]

  public init(id: String, to: String, category: String = "", name: String = "", fields: [JiraField] = []) {
    self.id = id
    self.to = to
    self.category = category
    self.name = name
    self.fields = fields
  }

  private enum CodingKeys: String, CodingKey {
    case id, to, name, fields
  }

  private struct Status: Decodable {
    var name: String?
    var statusCategory: Category?
  }

  private struct Category: Decodable {
    var key: String?
  }

  /// Decodes `{ id, name, to: { name, statusCategory: { key } }, fields: { <id>: { name, required, allowedValues } } }`,
  /// the missing fields being empty.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let status = try container.decodeIfPresent(Status.self, forKey: .to)
    let raw = (try? container.decodeIfPresent([String: JiraRawField].self, forKey: .fields)) ?? [:]
    let fields = JiraRawField.fields(raw)
    self.init(
      id: try container.decodeIfPresent(String.self, forKey: .id) ?? "", to: status?.name ?? "",
      category: status?.statusCategory?.key ?? "",
      name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
      fields: fields)
  }
}

/// An error of Jira, with its message.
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
  /// The name of the status `transition(_:to:)` falls back to any done status for.
  public static let statusDone = "Done"

  public let baseURL: String
  let email: String
  let token: String
  let send: Send

  public init(baseURL: String, email: String, token: String, send: @escaping Send) {
    self.baseURL = Self.trimmingTrailingSlashes(baseURL)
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

  /// Returns a client from `JIRA_URL`, `JIRA_USER` and `JIRA_API_TOKEN` in `environment`, nil when one is missing.
  public static func fromEnvironment(_ environment: [String: String], send: @escaping Send) -> JiraClient? {
    guard let url = environment["JIRA_URL"], let user = environment["JIRA_USER"],
      let token = environment["JIRA_API_TOKEN"], !url.isEmpty, !user.isEmpty, !token.isEmpty
    else {
      return nil
    }
    return JiraClient(baseURL: url, email: user, token: token, send: send)
  }

  /// Returns the client of this machine: the `jira` keyring entries (keychain on macOS, Secret Service elsewhere),
  /// else the `JIRA_*` environment variables, e.g. on a headless box.
  public static func live() throws -> JiraClient {
    let send: Send = { try HTTP.request($0, $1, headers: $2, json: $3) }
    do {
      return try fromKeyring(get: { try Keyring.get(service: $0, account: $1) }, send: send)
    } catch {
      if let client = fromEnvironment(ProcessInfo.processInfo.environment, send: send) {
        return client
      }
      throw JiraError("\(error); JIRA_URL, JIRA_USER and JIRA_API_TOKEN are not set either")
    }
  }

  /// Returns `url` without its trailing slashes.
  public static func trimmingTrailingSlashes(_ url: String) -> String {
    var url = Substring(url)
    while url.last == "/" {
      url.removeLast()
    }
    return String(url)
  }

  /// Returns the browse URL of the issue.
  public func issueURL(_ key: String) -> String {
    return baseURL + "/browse/" + key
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

  private struct SearchPage: Decodable {
    var issues: [JiraIssue]?
    var nextPageToken: String?
    var isLast: Bool?
  }

  private struct Transitions: Decodable {
    var transitions: [JiraTransition]?
  }

  private struct EditMeta: Decodable {
    var fields: [String: JiraRawField]?
  }

  private struct Myself: Decodable {
    var accountId: String
  }

  /// Returns all the issues matching the JQL query, following the pagination.
  public func search(_ jql: String, fields: [String] = ["summary", "status"]) throws -> [JiraIssue] {
    var issues: [JiraIssue] = []
    var token = ""
    while true {
      var body: [String: Any] = ["jql": jql, "fields": fields, "maxResults": 100]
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

  /// Returns the issue with `key`, e.g. `ABC-123`, with its summary, status, type and assignee.
  public func issue(_ key: String) throws -> JiraIssue {
    try Self.validate(key)
    return try request("GET", "/rest/api/3/issue/\(key)?fields=summary,status,assignee,issuetype", as: JiraIssue.self)
  }

  /// Returns what a picker shows of the issue `key` (`detailsText`), its description as Jira's wiki text (API v2).
  public func details(_ key: String) throws -> String {
    try Self.validate(key)
    let fields = "summary,status,issuetype,priority,assignee,reporter,created,updated,labels,description"
    return Self.detailsText(
      key, from: try send(method: "GET", path: "/rest/api/2/issue/\(key)?fields=\(fields)", body: nil))
  }

  /// Returns the title, status, type, priority, people, dates and labels of the issue `key` in `data` (a
  /// `/rest/api/2/issue` reply), a line each, then its description.
  public static func detailsText(_ key: String, from data: Data) -> String {
    let issue = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let fields = issue?["fields"] as? [String: Any] ?? [:]
    let name = { (field: String, inner: String) in (fields[field] as? [String: Any])?[inner] as? String }
    let day = { (field: String) in (fields[field] as? String).map { String($0.prefix(10)) } }
    var lines = ["\(key): \(fields["summary"] as? String ?? "")"]
    lines.append(
      [name("status", "name"), name("issuetype", "name"), name("priority", "name").map { "priority \($0)" }]
        .compactMap { $0 }.joined(separator: " · "))
    lines.append("Assignee: \(name("assignee", "displayName") ?? "unassigned")")
    if let reporter = name("reporter", "displayName") {
      lines.append("Reporter: \(reporter)")
    }
    lines.append(
      [day("created").map { "Created \($0)" }, day("updated").map { "updated \($0)" }].compactMap { $0 }
        .joined(separator: ", "))
    if let labels = fields["labels"] as? [String], !labels.isEmpty {
      lines.append("Labels: " + labels.joined(separator: ", "))
    }
    var text = lines.filter { !$0.isEmpty }.joined(separator: "\n")
    if let description = fields["description"] as? String, !description.isEmpty {
      text += "\n\n" + description.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return text
  }

  /// Returns the URLs in the issue's description (raw, without deduplication) and its remote links.
  public func links(of key: String) throws -> [String] {
    try Self.validate(key)
    let description = String(
      decoding: try send(method: "GET", path: "/rest/api/3/issue/\(key)?fields=description", body: nil), as: UTF8.self)
    let remote = try request("GET", "/rest/api/3/issue/\(key)/remotelink", as: [RemoteLink].self)
    return ContextLinks.urls(in: description) + remote.compactMap(\.object?.url)
  }

  private struct RemoteLink: Decodable {
    struct Object: Decodable {
      var url: String?
    }
    var object: Object?
  }

  /// Returns the children of the issue `key`, e.g. an epic's issues.
  public func children(of key: String) throws -> [JiraIssue] {
    try Self.validate(key)
    return try search("parent = \(key) ORDER BY rank", fields: ["summary", "status", "issuetype"])
  }

  /// Returns the transitions available on the issue now, with the fields of their screens.
  public func transitions(_ key: String) throws -> [JiraTransition] {
    try Self.validate(key)
    let path = "/rest/api/3/issue/\(key)/transitions?expand=transitions.fields"
    return try request("GET", path, as: Transitions.self).transitions ?? []
  }

  /// Applies the transition `id` to the issue, with the field values of its screen, e.g. `["resolution": ["id": "1"]]`.
  public func transition(_ key: String, id: String, fields: [String: Any] = [:]) throws {
    try Self.validate(key)
    var body: [String: Any] = ["transition": ["id": id]]
    if !fields.isEmpty {
      body["fields"] = fields
    }
    try send(method: "POST", path: "/rest/api/3/issue/\(key)/transitions", body: body)
  }

  /// Moves the issue to the `target` status with the first available transition leading to it.
  public func transition(_ key: String, to target: String) throws {
    let path = "/rest/api/3/issue/\(key)/transitions"
    let transitions = try request("GET", path, as: Transitions.self).transitions ?? []
    guard let transition = Self.pickTransition(transitions, target: target) else {
      throw JiraError("no transition to \"\(target)\" among \(transitions.count) available")
    }
    try send(method: "POST", path: path, body: ["transition": ["id": transition.id]])
  }

  /// Returns the fields of the issue that can be edited, with their allowed values (its edit metadata).
  public func editableFields(_ key: String) throws -> [JiraField] {
    try Self.validate(key)
    return JiraRawField.fields(
      try request("GET", "/rest/api/3/issue/\(key)/editmeta", as: EditMeta.self).fields ?? [:])
  }

  /// Sets fields of the issue, e.g. `["customfield_10010": ["id": "1"]]`.
  public func update(_ key: String, fields: [String: Any]) throws {
    try Self.validate(key)
    try send(method: "PUT", path: "/rest/api/3/issue/\(key)", body: ["fields": fields])
  }

  /// Returns the account id of the authenticated user.
  public func myAccountId() throws -> String {
    return try request("GET", "/rest/api/3/myself", as: Myself.self).accountId
  }

  /// Assigns the issue to the account `accountId`.
  public func assign(_ key: String, to accountId: String) throws {
    try Self.validate(key)
    try send(method: "PUT", path: "/rest/api/3/issue/\(key)/assignee", body: ["accountId": accountId])
  }

  private static func validate(_ key: String) throws {
    guard key.wholeMatch(of: /[A-Z][A-Z0-9_]+-[0-9]+/) != nil else {
      throw JiraError("invalid issue key \(key)")
    }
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
