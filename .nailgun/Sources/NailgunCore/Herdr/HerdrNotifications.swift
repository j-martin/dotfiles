import Foundation

/// A Herdr agent needing the user (`blocked`) or done, as logged by nailgun since Herdr keeps no history.
public struct HerdrNotification: Codable, Equatable, Sendable {
  public var date: Date
  /// `blocked` (needs you) or `done`.
  public var status: String
  public var terminal: String
  public var title: String
  public var directory: String

  public init(date: Date, status: String, terminal: String, title: String, directory: String) {
    self.date = date
    self.status = status
    self.terminal = terminal
    self.title = title
    self.directory = directory
  }

  private enum LegacyKeys: String, CodingKey {
    case folder
  }

  /// Decodes a notification, its `directory` read from `folder` in the lines logged before it was renamed.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    date = try container.decode(Date.self, forKey: .date)
    status = try container.decode(String.self, forKey: .status)
    terminal = try container.decode(String.self, forKey: .terminal)
    title = try container.decode(String.self, forKey: .title)
    directory =
      try container.decodeIfPresent(String.self, forKey: .directory)
      ?? decoder.container(keyedBy: LegacyKeys.self).decode(String.self, forKey: .folder)
  }

  /// What the picker shows of the status.
  public var label: String {
    return status == "blocked" ? "Needs you" : "Done"
  }
}

/// Turns the lines of Herdr core's `events.subscribe` (what `hc events --json` prints) into notifications: the
/// terminals turning `blocked` or `done`. The first line is a snapshot of every terminal, the next ones an `event` each,
/// e.g. a `status` change.
public struct HerdrNotifications: Sendable {
  /// The statuses logged.
  public static let logged: Set<String> = ["blocked", "done"]

  /// What is known of a terminal from the snapshot and the events since.
  private struct Known: Sendable {
    var status: String?
    var title: String?
    var directory: String?
  }

  /// The terminals by address; a terminal seen the first time is only remembered.
  private var known: [String: Known] = [:]

  public init() {}

  /// Returns the notifications of an event line, remembering what it reports of the terminals.
  public mutating func notifications(line: String, now: Date = Date()) -> [HerdrNotification] {
    guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
      return []
    }
    let snapshot = object["terminals"] as? [[String: Any]] ?? (object["result"] as? [String: Any])?["terminals"]
    if let terminals = snapshot as? [[String: Any]] {
      return terminals.compactMap { terminal in
        (terminal["address"] as? String).flatMap { update($0, with: terminal, now: now) }
      }
    }
    guard object["method"] as? String == "event", let params = object["params"] as? [String: Any],
      let address = params["terminal"] as? String, let data = params["data"] as? [String: Any]
    else {
      return []
    }
    return update(address, with: data, now: now).map { [$0] } ?? []
  }

  /// Remembers what `fields` say of the terminal at `address`, returning its notification when its status turned
  /// `blocked` or `done`.
  private mutating func update(_ address: String, with fields: [String: Any], now: Date) -> HerdrNotification? {
    let seen = known[address]
    var terminal = seen ?? Known()
    if let title = [fields["title"], fields["name"]].compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) {
      terminal.title = title
    }
    if let directory = fields["cwd"] as? String {
      terminal.directory = directory
    }
    guard fields.keys.contains("status") else {
      known[address] = terminal
      return nil
    }
    let status = Self.status(fields["status"])
    let previous = terminal.status
    terminal.status = status
    known[address] = terminal
    guard seen != nil, previous != status, Self.logged.contains(status) else {
      return nil
    }
    let milliseconds = fields["status_ms"] as? Double
    return HerdrNotification(
      date: milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now, status: status, terminal: address,
      title: terminal.title ?? address, directory: terminal.directory ?? "")
  }

  /// Returns the word of a status: its `state` when it is the record the program reported, e.g.
  /// `{"app": "claude-code", "state": "done"}`, the status itself when a word, empty for none.
  private static func status(_ value: Any?) -> String {
    if let record = value as? [String: Any] {
      return record["state"] as? String ?? ""
    }
    return value as? String ?? ""
  }

  /// Returns the JSON line of `notification` for the log file.
  public static func line(_ notification: HerdrNotification) throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(notification), as: UTF8.self)
  }

  /// Returns the notifications of the log `content`, the latest first, skipping invalid lines.
  public static func parse(_ content: String) -> [HerdrNotification] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return content.split(separator: "\n").compactMap {
      try? decoder.decode(HerdrNotification.self, from: Data($0.utf8))
    }
    .reversed()
  }
}
