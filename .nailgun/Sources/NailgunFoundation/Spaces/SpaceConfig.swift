import Foundation
import Yams

/// A task of a space: a bare key typed by hand, or an object filled by sync.
public struct SpaceTask: Equatable, Sendable, Codable {
  public var tracker: String?
  public var key: String
  public var title: String?
  public var status: String?
  public var url: String?
  /// Whether its tracker has it done (e.g. Jira's `done` status category), set by sync, absent when not.
  public var done: Bool?

  /// Returns a task.
  public init(
    tracker: String? = nil, key: String, title: String? = nil, status: String? = nil, url: String? = nil,
    done: Bool? = nil
  ) {
    self.tracker = tracker
    self.key = key
    self.title = title
    self.status = status
    self.url = url
    self.done = done
  }

  /// Whether it is done: as its tracker said at the last sync, else when its status is `Done`.
  public var isDone: Bool {
    return done ?? (status?.lowercased() == JiraClient.statusDone.lowercased())
  }

  /// Decodes a bare key, e.g. `PLT-1240`, or an object with a `key`.
  public init(from decoder: Decoder) throws {
    if let key = try? decoder.singleValueContainer().decode(String.self) {
      self.init(key: key)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      tracker: try container.decodeIfPresent(String.self, forKey: .tracker),
      key: try container.decode(String.self, forKey: .key),
      title: try container.decodeIfPresent(String.self, forKey: .title),
      status: try container.decodeIfPresent(String.self, forKey: .status),
      url: try container.decodeIfPresent(String.self, forKey: .url),
      done: try container.decodeIfPresent(Bool.self, forKey: .done))
  }
}

/// A context of a space: a directory or a URL, with an optional note saying why it matters.
public struct SpaceContext: Equatable, Sendable, Codable {
  public var path: String?
  public var url: String?
  public var note: String?

  /// Returns a context.
  public init(path: String? = nil, url: String? = nil, note: String? = nil) {
    self.path = path
    self.url = url
    self.note = note
  }

  /// Returns a context from a bare path or URL.
  public init(bare value: String) {
    if value.contains("://") {
      self.init(url: value)
    } else {
      self.init(path: value)
    }
  }

  /// Decodes a bare path or URL, or an object with a `path` or a `url` and an optional `note`.
  public init(from decoder: Decoder) throws {
    if let value = try? decoder.singleValueContainer().decode(String.self) {
      self.init(bare: value)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      path: try container.decodeIfPresent(String.self, forKey: .path),
      url: try container.decodeIfPresent(String.self, forKey: .url),
      note: try container.decodeIfPresent(String.self, forKey: .note))
  }
}

/// A repository of a space, a worktree of its main checkout, as sync lists it.
public struct SpaceRepository: Equatable, Sendable, Codable {
  /// The directory in the space, e.g. `infra-feat-plt-1234-fix-login`.
  public var path: String
  /// The main checkout, e.g. `~/src/github.com/org/infra`.
  public var repository: String
  public var branch: String?
  public var ticket: String?

  /// Returns a repository.
  public init(path: String, repository: String, branch: String? = nil, ticket: String? = nil) {
    self.path = path
    self.repository = repository
    self.branch = branch
    self.ticket = ticket
  }

  enum CodingKeys: String, CodingKey {
    case path, repository, kind, branch, ticket
  }

  /// The keys written before `repository` was spelled out, still read.
  enum LegacyKeys: String, CodingKey {
    case repository = "repo"
  }

  /// Decodes a repository, failing on a `kind` other than `worktree` (e.g. the `symlink` of spaces made before they only
  /// held worktrees).
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let path = try container.decode(String.self, forKey: .path)
    if let kind = try container.decodeIfPresent(String.self, forKey: .kind), kind != "worktree" {
      throw SpaceStore.Failure(
        description:
          "repository \(path) has `kind: \(kind)`: spaces only hold worktrees, symlinked repositories are no longer "
          + "supported: remove the link and its entry, then add a worktree with `space add`")
    }
    let legacy = try decoder.container(keyedBy: LegacyKeys.self)
    let repository =
      try container.decodeIfPresent(String.self, forKey: .repository)
      ?? legacy.decode(String.self, forKey: .repository)
    self.init(
      path: path, repository: repository,
      branch: try container.decodeIfPresent(String.self, forKey: .branch),
      ticket: try container.decodeIfPresent(String.self, forKey: .ticket))
  }

  /// Encodes the repository without its `kind`.
  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(path, forKey: .path)
    try container.encode(repository, forKey: .repository)
    try container.encodeIfPresent(branch, forKey: .branch)
    try container.encodeIfPresent(ticket, forKey: .ticket)
  }
}

/// A pull request of a space.
public struct SpacePullRequest: Equatable, Sendable, Codable {
  public var url: String
  /// `open`, `draft`, `merged` or `closed`.
  public var state: String?
  /// Its title and head branch, as sync last read them.
  public var title: String?
  public var branch: String?

  /// Returns a pull request.
  public init(url: String, state: String? = nil, title: String? = nil, branch: String? = nil) {
    self.url = url
    self.state = state
    self.title = title
    self.branch = branch
  }

  /// Decodes a bare URL or an object with a `url`.
  public init(from decoder: Decoder) throws {
    if let url = try? decoder.singleValueContainer().decode(String.self) {
      self.init(url: url)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      url: try container.decode(String.self, forKey: .url),
      state: try container.decodeIfPresent(String.self, forKey: .state),
      title: try container.decodeIfPresent(String.self, forKey: .title),
      branch: try container.decodeIfPresent(String.self, forKey: .branch))
  }
}

/// The `type` of a space in its `space.yaml`: `work` (the default when missing) or `ephemeral` (with a `subtype`).
public enum SpaceType: String, Equatable, Sendable, Codable, CaseIterable {
  /// A space to work in, e.g. on a ticket.
  case work
  /// A short-lived space, its `subtype` telling which: done or stale sooner (`spaces.ephemeralDays`).
  case ephemeral
  /// The type of review spaces before `ephemeral`, still read; sync rewrites it as `ephemeral` with
  /// `subtype: review`.
  case review
}

/// The `subtype` of an ephemeral space in its `space.yaml`.
public enum SpaceSubtype: String, Equatable, Sendable, Codable, CaseIterable {
  /// A space reviewing a PR, kept on its head by sync.
  case review
  /// A scratch space (`space scratch`), e.g. an agent answering a prompt.
  case scratch
}

/// The content of a `space.yaml`, every key optional.
public struct SpaceConfig: Equatable, Sendable, Codable {
  public var name: String?
  /// `work` or `ephemeral` (`review` from before), nil when missing (another value is read as missing).
  public var type: SpaceType?
  /// What an `ephemeral` space is, nil when missing or unknown.
  public var subtype: SpaceSubtype?
  public var root: String?
  public var branch: String?
  public var tasks: [SpaceTask]
  public var contexts: [SpaceContext]
  public var contextsIgnored: [String]
  public var repositories: [SpaceRepository]
  public var prs: [SpacePullRequest]
  /// Where the work came from, e.g. the Slack thread `space intake` read: the space's agent updates it when the PR is
  /// ready and asks its participants to review.
  public var origin: String?
  /// Its todos, a Reminders list `nailgun todo` uses in it; nil for the dotfiles' `Dotfiles`.
  public var todos: SpaceTodos?
  /// Set while it is hidden until something happens, see `SpaceSnooze`.
  public var snoozed: SpaceSnooze?
  /// Set once the sync woke it, until reported, see `SpaceWake`.
  public var woke: SpaceWake?
  /// The agent sessions run in it, latest first, kept until it is removed, see `AgentSession`.
  public var sessions: [AgentSession]

  enum CodingKeys: String, CodingKey {
    case name, type, subtype, root, branch, tasks, contexts, contextsIgnored, repositories, prs, origin, todos
    case snoozed, woke, sessions
  }

  /// The keys written before `repositories` was spelled out, still read; sync rewrites them.
  enum LegacyKeys: String, CodingKey {
    case repositories = "repos"
    case contextsIgnored = "contexts_ignored"
    case todoList = "todo_list"
  }

  /// Returns a configuration.
  public init(
    name: String? = nil, type: SpaceType? = nil, subtype: SpaceSubtype? = nil, root: String? = nil,
    branch: String? = nil, tasks: [SpaceTask] = [], contexts: [SpaceContext] = [],
    contextsIgnored: [String] = [], repositories: [SpaceRepository] = [], prs: [SpacePullRequest] = [],
    origin: String? = nil, todos: SpaceTodos? = nil,
    snoozed: SpaceSnooze? = nil, woke: SpaceWake? = nil, sessions: [AgentSession] = []
  ) {
    self.name = name
    self.type = type
    self.subtype = subtype
    self.root = root
    self.branch = branch
    self.tasks = tasks
    self.contexts = contexts
    self.contextsIgnored = contextsIgnored
    self.repositories = repositories
    self.prs = prs
    self.origin = origin
    self.todos = todos
    self.snoozed = snoozed
    self.woke = woke
    self.sessions = sessions
  }

  /// Decodes a `space.yaml`, missing and null keys being empty, except `root: ~`, YAML's null, read as the home directory.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let legacy = try decoder.container(keyedBy: LegacyKeys.self)
    let homeRoot = try container.contains(.root) && container.decodeNil(forKey: .root)
    self.init(
      name: try container.decodeIfPresent(String.self, forKey: .name),
      type: (try? container.decodeIfPresent(String.self, forKey: .type)).flatMap { $0.flatMap(SpaceType.init) },
      subtype: (try? container.decodeIfPresent(String.self, forKey: .subtype)).flatMap {
        $0.flatMap(SpaceSubtype.init)
      },
      root: homeRoot ? "~" : try container.decodeIfPresent(String.self, forKey: .root),
      branch: try container.decodeIfPresent(String.self, forKey: .branch),
      tasks: try container.decodeIfPresent([SpaceTask].self, forKey: .tasks) ?? [],
      contexts: try container.decodeIfPresent([SpaceContext].self, forKey: .contexts) ?? [],
      contextsIgnored: try container.decodeIfPresent([String].self, forKey: .contextsIgnored)
        ?? legacy.decodeIfPresent([String].self, forKey: .contextsIgnored) ?? [],
      repositories: try container.decodeIfPresent([SpaceRepository].self, forKey: .repositories)
        ?? legacy.decodeIfPresent([SpaceRepository].self, forKey: .repositories) ?? [],
      prs: try container.decodeIfPresent([SpacePullRequest].self, forKey: .prs) ?? [],
      origin: try container.decodeIfPresent(String.self, forKey: .origin),
      todos: try container.decodeIfPresent(SpaceTodos.self, forKey: .todos)
        ?? legacy.decodeIfPresent(String.self, forKey: .todoList).map { SpaceTodos(list: $0) },
      snoozed: try? container.decodeIfPresent(SpaceSnooze.self, forKey: .snoozed),
      woke: try? container.decodeIfPresent(SpaceWake.self, forKey: .woke),
      sessions: (try? container.decodeIfPresent([AgentSession].self, forKey: .sessions)) ?? [])
  }

  /// Returns the configuration in `text`, empty for an empty document.
  public static func parse(_ text: String) throws -> SpaceConfig {
    guard let node = try Yams.compose(yaml: text), node.mapping != nil else {
      return SpaceConfig()
    }
    return try YAMLDecoder().decode(SpaceConfig.self, from: node)
  }
}

/// The todos of a space (`todos` in `space.yaml`): the Reminders list holding them and the types offered for them.
public struct SpaceTodos: Codable, Equatable, Sendable {
  public var list: String
  public var types: [String]

  /// Returns the todos of `list`.
  public init(list: String, types: [String] = []) {
    self.list = list
    self.types = types
  }

  /// Decodes them, `types` empty when missing.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      list: try container.decode(String.self, forKey: .list),
      types: try container.decodeIfPresent([String].self, forKey: .types) ?? [])
  }
}
