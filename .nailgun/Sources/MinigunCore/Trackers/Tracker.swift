import Foundation

/// A task of a tracker, e.g. a Jira issue.
public struct TrackerTask: Equatable, Sendable {
  /// Where a status stands, from the tracker's status category, never from its name.
  public enum Stage: String, Equatable, Sendable {
    case toDo, inProgress, done, unknown
  }

  public var key: String
  public var title: String
  public var status: String
  public var stage: Stage
  /// e.g. `Epic`, empty when the tracker has no types.
  public var type: String
  public var url: String
  /// Its assignee's display name, empty when unassigned.
  public var assignee: String
  public var assignedToMe: Bool

  public init(
    key: String, title: String, status: String = "", stage: Stage = .unknown, type: String = "", url: String = "",
    assignee: String = "", assignedToMe: Bool = false
  ) {
    self.key = key
    self.title = title
    self.status = status
    self.stage = stage
    self.type = type
    self.url = url
    self.assignee = assignee
    self.assignedToMe = assignedToMe
  }

  /// Whether it has children to pick from, e.g. a Jira epic.
  public var isEpic: Bool {
    return type.lowercased() == "epic"
  }
}

/// A field to fill for a transition, with its options when it has a fixed set.
public struct TrackerField: Equatable, Sendable, Codable {
  public var id: String
  public var name: String
  public var options: [JiraField.Option]
  public var isArray: Bool
  /// Whether it is the task's assignee, set to the authenticated user rather than asked.
  public var isAssignee: Bool

  public init(
    id: String, name: String, options: [JiraField.Option] = [], isArray: Bool = false, isAssignee: Bool = false
  ) {
    self.id = id
    self.name = name
    self.options = options
    self.isArray = isArray
    self.isAssignee = isAssignee
  }
}

/// A value given to a transition field.
public enum TrackerFieldValue: Equatable, Sendable {
  case option(String)
  case options([String])
  case text(String)
}

/// A transition available on a task, with the fields its screen requires.
public struct TrackerTransition: Equatable, Sendable {
  public var id: String
  /// The transition's name, e.g. `Start progress`.
  public var name: String
  /// The status it leads to.
  public var to: String
  public var stage: TrackerTask.Stage
  public var requiredFields: [TrackerField]

  public init(id: String, name: String, to: String, stage: TrackerTask.Stage, requiredFields: [TrackerField] = []) {
    self.id = id
    self.name = name
    self.to = to
    self.stage = stage
    self.requiredFields = requiredFields
  }

  /// What a picker shows, e.g. `Start progress → In Progress`.
  public var label: String {
    return name.isEmpty || name == to ? to : "\(name) → \(to)"
  }
}

/// A transition refused because of fields the tracker did not report as required, e.g. a workflow validator.
public struct TrackerMissingFields: Error, CustomStringConvertible {
  /// Field ids with the tracker's message about each.
  public var fields: [(id: String, message: String)]

  public var description: String {
    return "missing fields: " + fields.map { "\($0.id) (\($0.message))" }.joined(separator: ", ")
  }
}

/// A transition refused with messages only, e.g. a Jira workflow validator's `Classification and Assignee are
/// Required`, naming the fields to set on the task first.
public struct TrackerRefused: Error, CustomStringConvertible {
  public var messages: [String]

  public init(messages: [String]) {
    self.messages = messages
  }

  public var description: String {
    return messages.joined(separator: " ")
  }

  /// Returns the fields of `fields` its messages name, as whole words, case ignored.
  public func named(among fields: [TrackerField]) -> [TrackerField] {
    let text = description
    return fields.filter { field in
      let pattern = "\\b" + NSRegularExpression.escapedPattern(for: field.name) + "\\b"
      return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
  }
}

/// A task tracker: Jira today, GitHub issues or Linear later, without changing the space model.
public protocol Tracker {
  /// Its name in `space.yaml` `tasks[].tracker`, e.g. `jira`.
  var name: String { get }
  /// Returns the task `key`.
  func task(_ key: String) throws -> TrackerTask
  /// Returns the children of the task `key`, e.g. an epic's issues; none for a tracker without them.
  func children(of key: String) throws -> [TrackerTask]
  /// Returns the transitions available on the task now; none for a tracker without them.
  func transitions(_ key: String) throws -> [TrackerTransition]
  /// Applies `transition` with the `values` of its fields, throwing `TrackerMissingFields` when the tracker asks for
  /// more.
  func transition(_ key: String, _ transition: TrackerTransition, values: [String: TrackerFieldValue]) throws
  /// Assigns the task to the authenticated user.
  func assignToMe(_ key: String) throws
  /// Returns the fields of the task that can be set, with their options, those last read for its project unless
  /// `refresh`; none for a tracker without them.
  func editableFields(_ key: String, refresh: Bool) throws -> [TrackerField]
  /// Sets the `values` of fields of the task.
  func update(_ key: String, values: [String: TrackerFieldValue]) throws
  /// Returns the task's URL.
  func url(of key: String) -> String
  /// Returns the links in the task (its description and attached links), for the space's contexts.
  func links(of key: String) throws -> [String]
  /// Returns what a picker shows of the task: its title, status, people and description, a line each.
  func details(of key: String) throws -> String
}

extension Tracker {
  /// Returns the task's title, status, type and assignee, for a tracker without more.
  public func details(of key: String) throws -> String {
    let task = try task(key)
    return [
      "\(task.key): \(task.title)", "Status: \(task.status)", task.type.isEmpty ? "" : "Type: \(task.type)",
      "Assignee: \(task.assignee.isEmpty ? "unassigned" : task.assignee)",
    ].filter { !$0.isEmpty }.joined(separator: "\n")
  }

  /// Returns no links, for a tracker that cannot tell.
  public func links(of key: String) throws -> [String] {
    return []
  }

  /// Returns no field, for a tracker that cannot tell.
  public func editableFields(_ key: String, refresh: Bool) throws -> [TrackerField] {
    return []
  }

  /// Fails, for a tracker whose tasks cannot be edited.
  public func update(_ key: String, values: [String: TrackerFieldValue]) throws {
    throw SpaceStore.Failure(description: "\(name) cannot set the fields of \(key)")
  }
}

/// The trackers by name, made on first use, from any thread.
public final class Trackers: @unchecked Sendable {
  private let make: (String) throws -> Tracker
  private let lock = NSLock()
  private var made: [String: Tracker] = [:]
  public let defaultName: String

  /// Returns the registry, `make` building a tracker from its name and `defaultName` naming the one of tasks without
  /// a tracker.
  public init(defaultName: String, make: @escaping (String) throws -> Tracker) {
    self.defaultName = defaultName
    self.make = make
  }

  /// Returns the live trackers: Jira only for now.
  public static func live(defaultName: String) -> Trackers {
    return Trackers(defaultName: defaultName) { name in
      switch name {
      case "jira":
        return JiraTracker(client: try JiraClient.live())
      default:
        throw SpaceStore.Failure(description: "No \(name) tracker: only jira is supported")
      }
    }
  }

  /// Returns the tracker named `name`, the default one when nil or empty.
  public func tracker(_ name: String?) throws -> Tracker {
    let resolved = (name?.isEmpty ?? true) ? defaultName : name!
    lock.lock()
    defer { lock.unlock() }
    if let tracker = made[resolved] {
      return tracker
    }
    let tracker = try make(resolved)
    made[resolved] = tracker
    return tracker
  }
}

/// Jira as a `Tracker`.
public final class JiraTracker: Tracker, @unchecked Sendable {
  public let name = "jira"
  let client: JiraClient
  private let accountId = Concurrent.Locked<String?>(nil)
  /// Where the editable fields of each project are cached, e.g. a field's allowed values.
  let fieldsCache: String

  /// The default `fieldsCache`.
  public static let defaultFieldsCache = Paths.expand("~/.local/share/nailgun/jira-fields.json")

  /// Returns the tracker over `client`.
  public init(client: JiraClient, fieldsCache: String = JiraTracker.defaultFieldsCache) {
    self.client = client
    self.fieldsCache = fieldsCache
  }

  static func stage(_ category: String) -> TrackerTask.Stage {
    switch category {
    case "new": return .toDo
    case "indeterminate": return .inProgress
    case "done": return .done
    default: return .unknown
    }
  }

  private func myAccountId() throws -> String {
    if let known = accountId.withLock({ $0 }) {
      return known
    }
    let id = try client.myAccountId()
    accountId.withLock { $0 = id }
    return id
  }

  private func task(from issue: JiraIssue, me: String?) -> TrackerTask {
    return TrackerTask(
      key: issue.key, title: issue.summary, status: issue.status, stage: Self.stage(issue.statusCategory),
      type: issue.type, url: client.issueURL(issue.key), assignee: issue.assignee,
      assignedToMe: me != nil && !issue.assigneeAccountId.isEmpty && issue.assigneeAccountId == me)
  }

  public func task(_ key: String) throws -> TrackerTask {
    let issue = try client.issue(key)
    let me = issue.assigneeAccountId.isEmpty ? nil : try? myAccountId()
    return task(from: issue, me: me)
  }

  public func links(of key: String) throws -> [String] {
    return try client.links(of: key)
  }

  public func details(of key: String) throws -> String {
    return try client.details(key)
  }

  public func children(of key: String) throws -> [TrackerTask] {
    return try client.children(of: key).map { task(from: $0, me: nil) }
  }

  public func transitions(_ key: String) throws -> [TrackerTransition] {
    return try client.transitions(key).map { transition in
      TrackerTransition(
        id: transition.id, name: transition.name, to: transition.to, stage: Self.stage(transition.category),
        requiredFields: transition.fields.filter(\.required).map {
          TrackerField(id: $0.id, name: $0.name, options: $0.options, isArray: $0.isArray)
        })
    }
  }

  public func transition(_ key: String, _ transition: TrackerTransition, values: [String: TrackerFieldValue]) throws {
    do {
      try client.transition(key, id: transition.id, fields: Self.fields(values))
    } catch {
      if let missing = Self.missingFields(in: "\(error)") {
        throw missing
      }
      if let refused = Self.refusal(in: "\(error)") {
        throw refused
      }
      throw error
    }
  }

  public func update(_ key: String, values: [String: TrackerFieldValue]) throws {
    try client.update(key, fields: Self.fields(values))
  }

  /// Returns the fields of the issue that can be set, cached by project in `fieldsCache`, read again when `refresh`
  /// or not cached; its assignee marked as such.
  public func editableFields(_ key: String, refresh: Bool) throws -> [TrackerField] {
    let project = String(key.prefix { $0 != "-" })
    var cache =
      (try? JSONDecoder().decode(
        [String: [TrackerField]].self, from: Data(contentsOf: URL(fileURLWithPath: fieldsCache)))) ?? [:]
    if !refresh, let cached = cache[project] {
      return cached
    }
    let fields = try client.editableFields(key).map {
      TrackerField(id: $0.id, name: $0.name, options: $0.options, isArray: $0.isArray, isAssignee: $0.id == "assignee")
    }
    cache[project] = fields
    try? FileManager.default.createDirectory(
      atPath: (fieldsCache as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try? JSONEncoder().encode(cache).write(to: URL(fileURLWithPath: fieldsCache), options: .atomic)
    return fields
  }

  /// Returns `values` as Jira field values: `{id}` for options, the text otherwise.
  static func fields(_ values: [String: TrackerFieldValue]) -> [String: Any] {
    var fields: [String: Any] = [:]
    for (id, value) in values {
      switch value {
      case .option(let option): fields[id] = ["id": option]
      case .options(let options): fields[id] = options.map { ["id": $0] }
      case .text(let text): fields[id] = text
      }
    }
    return fields
  }

  /// Returns the `errorMessages` of a refused request without field `errors`, e.g. a workflow validator's
  /// `{"errorMessages":["Classification and Assignee are Required"],"errors":{}}`.
  static func refusal(in message: String) -> TrackerRefused? {
    guard let start = message.firstIndex(of: "{"), let end = message.lastIndex(of: "}"),
      let data = String(message[start...end]).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let messages = object["errorMessages"] as? [String], !messages.isEmpty
    else {
      return nil
    }
    return TrackerRefused(messages: messages)
  }

  /// Returns the fields named in a refused request's `errors`, e.g. `{"errors":{"customfield_1":"... is required"}}`.
  static func missingFields(in message: String) -> TrackerMissingFields? {
    guard let start = message.firstIndex(of: "{"), let end = message.lastIndex(of: "}"),
      let data = String(message[start...end]).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let errors = object["errors"] as? [String: String], !errors.isEmpty
    else {
      return nil
    }
    return TrackerMissingFields(fields: errors.sorted { $0.key < $1.key }.map { (id: $0.key, message: $0.value) })
  }

  public func assignToMe(_ key: String) throws {
    try client.assign(key, to: try myAccountId())
  }

  public func url(of key: String) -> String {
    return client.issueURL(key)
  }
}
