import Foundation

/// A space hidden until something happens (`space snooze`): its Herdr space closed and the pickers marking it
/// snoozed, until the sync wakes it (see `wakeReason`). Written in `space.yaml` as `snoozed:` with `since`, `until` when
/// given, and the status of each of its tickets when snoozed, e.g. `PLT-1234: In Progress`.
public struct SpaceSnooze: Equatable, Sendable, Codable {
  public var since: Date
  /// The day it wakes at the latest, `YYYY-MM-DD`.
  public var until: String?
  /// The status of each of its tickets when snoozed, by key.
  public var statuses: [String: String]

  /// Returns a snooze.
  public init(since: Date, until: String? = nil, statuses: [String: String] = [:]) {
    self.since = since
    self.until = until
    self.statuses = statuses
  }

  /// Returns the snooze of `space` from `now`, until the day `until` when given, keeping the status of its tickets.
  public static func of(_ space: Space, until: String?, now: Date = Date()) -> SpaceSnooze {
    var statuses: [String: String] = [:]
    for task in space.config.tasks {
      if let status = task.status {
        statuses[task.key] = status
      }
    }
    return SpaceSnooze(since: now, until: until, statuses: statuses)
  }

  /// Returns `text` as an `until` day when it is one, `YYYY-MM-DD`, nil otherwise.
  public static func day(_ text: String) -> String? {
    return text.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) == nil ? nil : text
  }

  /// Returns why the space wakes at `now`, nil while nothing happened: `until` reached, a ticket moved to a status
  /// other than done (one moved to done shows the space done instead), or a review of one of its PRs since `since` by
  /// someone else than the PR's author.
  public func wakeReason(
    tasks: [SpaceTask], reviews: [PullRequestReview], now: Date = Date(), timeZone: TimeZone = .current
  ) -> String? {
    for task in tasks {
      guard let before = statuses[task.key], let status = task.status, status != before, !task.isDone else {
        continue
      }
      return "\(task.key) is \(status)"
    }
    if let review = reviews.first(where: { $0.submittedAt > since && $0.author != $0.pullRequestAuthor }) {
      return "\(review.pullRequest) \(review.verb) by \(review.author)"
    }
    if let until, Self.dayFormatter(timeZone).string(from: now) >= until {
      return "snoozed until \(until)"
    }
    return nil
  }

  private static func dayFormatter(_ timeZone: TimeZone) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
  }

  /// Its `space.yaml` block: `since`, `until`, then the ticket statuses by key.
  public var value: SpaceYAML.Value {
    let tickets = statuses.keys.sorted().map { ($0, statuses[$0]) }
    return .object([("since", ISO8601DateFormatter().string(from: since)), ("until", until)] + tickets)
  }

  public init(from decoder: Decoder) throws {
    var fields = try decoder.singleValueContainer().decode([String: String].self)
    guard let since = fields.removeValue(forKey: "since").flatMap({ ISO8601DateFormatter().date(from: $0) }) else {
      throw DecodingError.dataCorrupted(
        DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "snoozed needs a since date"))
    }
    let until = fields.removeValue(forKey: "until")
    self.init(since: since, until: until, statuses: fields)
  }

  public func encode(to encoder: Encoder) throws {
    var fields = statuses
    fields["since"] = ISO8601DateFormatter().string(from: since)
    fields["until"] = until
    var container = encoder.singleValueContainer()
    try container.encode(fields)
  }
}

/// Why and when a snoozed space woke, written in `space.yaml` as `woke:` until `space woken --ack` reports it.
public struct SpaceWake: Equatable, Sendable, Codable {
  public var at: Date
  public var reason: String
  /// The URLs it is about, e.g. the PRs just merged, linked from its reminder.
  public var links: [String]

  /// Returns a wake.
  public init(at: Date, reason: String, links: [String] = []) {
    self.at = at
    self.reason = reason
    self.links = links
  }

  /// Its `space.yaml` block, its links on one line, separated by spaces.
  public var value: SpaceYAML.Value {
    return .object([
      ("at", ISO8601DateFormatter().string(from: at)), ("reason", reason),
      ("links", links.isEmpty ? nil : links.joined(separator: " ")),
    ])
  }

  enum CodingKeys: String, CodingKey {
    case at, reason, links
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let text = try container.decode(String.self, forKey: .at)
    guard let at = ISO8601DateFormatter().date(from: text) else {
      throw DecodingError.dataCorruptedError(forKey: .at, in: container, debugDescription: "not a date: \(text)")
    }
    let links = (try container.decodeIfPresent(String.self, forKey: .links)) ?? ""
    self.init(
      at: at, reason: try container.decode(String.self, forKey: .reason),
      links: links.split(separator: " ").map(String.init))
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(ISO8601DateFormatter().string(from: at), forKey: .at)
    try container.encode(reason, forKey: .reason)
    if !links.isEmpty {
      try container.encode(links.joined(separator: " "), forKey: .links)
    }
  }
}

/// A review of a pull request.
public struct PullRequestReview: Equatable, Sendable {
  /// The pull request, as shown, e.g. `org/api#7`.
  public var pullRequest: String
  public var pullRequestAuthor: String?
  public var author: String
  /// GitHub's state: `APPROVED`, `CHANGES_REQUESTED` or `COMMENTED`.
  public var state: String
  public var submittedAt: Date

  /// Returns a review.
  public init(pullRequest: String, pullRequestAuthor: String?, author: String, state: String, submittedAt: Date) {
    self.pullRequest = pullRequest
    self.pullRequestAuthor = pullRequestAuthor
    self.author = author
    self.state = state
    self.submittedAt = submittedAt
  }

  /// What the review did, e.g. `approved`.
  public var verb: String {
    switch state {
    case "APPROVED": return "approved"
    case "CHANGES_REQUESTED": return "had changes requested"
    default: return "reviewed"
    }
  }
}

/// Snoozes and wakes spaces, writing `space.yaml` under the space's lock.
public enum SpaceSnoozes {
  /// Snoozes `space` from `now`, until the day `until` when given (`YYYY-MM-DD`), and returns it.
  @discardableResult
  public static func snooze(_ space: Space, until: String?, store: SpaceStore, now: Date = Date()) throws -> Space {
    if let until, SpaceSnooze.day(until) == nil {
      throw SpaceStore.Failure(description: "--until takes a day, YYYY-MM-DD: \(until)")
    }
    return try edit(space, store: store) { current, text in
      let snooze = SpaceSnooze.of(current, until: until, now: now)
      current.config.snoozed = snooze
      current.config.woke = nil
      return SpaceYAML.replace(key: "snoozed", with: snooze.value, in: SpaceYAML.remove(key: "woke", in: text))
    }
  }

  /// Wakes `space` by hand, forgetting a wake not reported yet, and returns it.
  @discardableResult
  public static func wake(_ space: Space, store: SpaceStore) throws -> Space {
    return try edit(space, store: store) { current, text in
      current.config.snoozed = nil
      current.config.woke = nil
      return SpaceYAML.remove(key: "woke", in: SpaceYAML.remove(key: "snoozed", in: text))
    }
  }

  /// Returns the spaces `space snooze` offers to pick: the dated ones not snoozed, newest first.
  public static func offered(_ spaces: [Space]) -> [Space] {
    return spaces.filter { $0.kind != .undated && $0.config.snoozed == nil }.sorted { $0.directory > $1.directory }
  }

  /// Returns the spaces the sync woke whose wake is not reported yet, the earliest first.
  public static func woken(in store: SpaceStore) -> [Space] {
    return store.list().filter { $0.config.woke != nil }.sorted {
      ($0.config.woke?.at ?? .distantPast) < ($1.config.woke?.at ?? .distantPast)
    }
  }

  /// Forgets the wake of `space` once reported.
  public static func acknowledge(_ space: Space, store: SpaceStore) throws {
    try edit(space, store: store) { current, text in
      current.config.woke = nil
      return SpaceYAML.remove(key: "woke", in: text)
    }
  }

  @discardableResult
  private static func edit(_ space: Space, store: SpaceStore, _ change: (inout Space, String) -> String) throws
    -> Space
  {
    return try SpaceLock.with(space: space.path) {
      var current = store.load(space.path)
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      try change(&current, text).write(toFile: current.configPath, atomically: true, encoding: .utf8)
      return current
    }
  }
}
