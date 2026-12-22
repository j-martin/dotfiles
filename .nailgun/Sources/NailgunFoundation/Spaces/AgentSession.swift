import Foundation

/// An agent session (Claude, Copilot or OpenCode) run in a space, recorded in its `space.yaml` `sessions` so it can be
/// resumed (`space resume`) until the space is removed.
public struct AgentSession: Equatable, Sendable, Codable {
  /// `claude`, `copilot` or `opencode`.
  public var tool: String
  public var id: String
  public var title: String?
  /// The directory it runs in.
  public var cwd: String
  /// When it was last active.
  public var updated: Date?
  /// Whether a terminal ran it when agents were last seen running in the space: what `space resume --last` reopens.
  public var open: Bool

  /// The tools whose sessions are recorded.
  public static let tools = ["claude", "copilot", "opencode"]

  /// Returns a session.
  public init(tool: String, id: String, title: String? = nil, cwd: String, updated: Date? = nil, open: Bool = false) {
    self.tool = tool
    self.id = id
    self.title = title
    self.cwd = cwd
    self.updated = updated
    self.open = open
  }

  /// `<tool>:<id>`, as the `jm.session` label of its terminal.
  public var key: String {
    return tool + ":" + id
  }

  /// Returns the session of a `jm.session` label (`<tool>:<id>`) of a terminal in `cwd`, nil for another label.
  public static func labeled(_ label: String, cwd: String) -> AgentSession? {
    let parts = label.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, tools.contains(parts[0]), !parts[1].isEmpty else {
      return nil
    }
    return AgentSession(tool: parts[0], id: parts[1], cwd: cwd)
  }

  /// The command resuming it, run in its directory.
  public var resumeCommand: [String] {
    switch tool {
    case "opencode": return ["opencode", "--session", id]
    default: return [tool, "--resume=\(id)"]
    }
  }

  /// What a picker shows: its title, else its tool and id.
  public var shown: String {
    let name = title.flatMap { $0.isEmpty ? nil : $0 } ?? id
    return "\(tool): \(name)"
  }

  /// Returns `recorded` updated with the sessions `found`, the new ones added, none removed, latest first; when
  /// `openKeys` is given (agents run in the space), each is open when a terminal runs it, closed otherwise.
  public static func merge(_ recorded: [AgentSession], found: [AgentSession], openKeys: Set<String>?) -> [AgentSession]
  {
    var merged = recorded
    for session in found {
      if let index = merged.firstIndex(where: { $0.key == session.key }) {
        let before = merged[index]
        merged[index].title = session.title ?? before.title
        merged[index].updated = [before.updated, session.updated].compactMap { $0 }.max()
        merged[index].cwd = session.cwd
      } else {
        merged.append(session)
      }
    }
    if let openKeys {
      for index in merged.indices {
        merged[index].open = openKeys.contains(merged[index].key)
      }
    }
    return merged.enumerated().sorted { left, right in
      let leftDate = left.element.updated ?? .distantPast
      let rightDate = right.element.updated ?? .distantPast
      return leftDate != rightDate ? leftDate > rightDate : left.offset < right.offset
    }.map(\.element)
  }

  enum CodingKeys: String, CodingKey {
    case tool, id, title, cwd, updated, state
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      tool: try container.decode(String.self, forKey: .tool), id: try container.decode(String.self, forKey: .id),
      title: try container.decodeIfPresent(String.self, forKey: .title),
      cwd: try container.decode(String.self, forKey: .cwd),
      updated: try container.decodeIfPresent(String.self, forKey: .updated).flatMap {
        ISO8601DateFormatter().date(from: $0)
      },
      open: try container.decodeIfPresent(String.self, forKey: .state) == "open")
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(tool, forKey: .tool)
    try container.encode(id, forKey: .id)
    try container.encodeIfPresent(title, forKey: .title)
    try container.encode(cwd, forKey: .cwd)
    try container.encodeIfPresent(updated.map { ISO8601DateFormatter().string(from: $0) }, forKey: .updated)
    try container.encode(open ? "open" : "closed", forKey: .state)
  }

  /// Its `space.yaml` entry.
  public var value: SpaceYAML.Value {
    return .object([
      ("tool", tool), ("id", id), ("title", title), ("cwd", cwd),
      ("updated", updated.map { ISO8601DateFormatter().string(from: $0) }), ("state", open ? "open" : "closed"),
    ])
  }
}
