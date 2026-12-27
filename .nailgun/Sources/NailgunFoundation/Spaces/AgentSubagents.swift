import Foundation

/// A sub-agent an agent runs in its own process, which Herdr shows no terminal for: an OpenCode child session.
public struct AgentSubagent: Codable, Equatable {
  /// The session running it, `<tool>:<id>` as a terminal's `jm.session` label.
  public var parent: String
  public var tool: String
  public var id: String
  public var title: String?
  /// The kind of agent (e.g. `general`, `explore`).
  public var agent: String?
  /// `working` while it runs, else `idle`.
  public var status: String
  public var updated: Date?

  public init(
    parent: String, tool: String, id: String, title: String?, agent: String?, status: String, updated: Date?
  ) {
    self.parent = parent
    self.tool = tool
    self.id = id
    self.title = title
    self.agent = agent
    self.status = status
    self.updated = updated
  }
}

extension AgentSessionFinder {
  struct OpenCodeChildRow: Decodable {
    var id: String
    var parent: String
    var title: String?
    var agent: String?
    var updated: Double?
    var busy: Double?
    var idle: Double?
    var archived: Double?

    enum CodingKeys: String, CodingKey {
      case id, title, agent
      case parent = "parent_id"
      case updated = "time_updated"
      case busy = "time_busy"
      case idle = "time_idle"
      case archived = "time_archived"
    }

    /// Whether it is running: busy since it last went idle.
    var working: Bool {
      guard let busy else {
        return false
      }
      return idle.map { $0 < busy } ?? true
    }
  }

  /// Returns the sub-agents of `sessions` (`<tool>:<id>`) and of theirs, depth first, the running ones only unless
  /// `idle`; only OpenCode's are known (its child sessions).
  public func subagents(of sessions: [String], idle: Bool = false) -> [AgentSubagent] {
    let roots = sessions.compactMap { session -> String? in
      let parts = session.split(separator: ":", maxSplits: 1).map(String.init)
      return parts.count == 2 && parts[0] == "opencode" ? parts[1] : nil
    }
    guard !roots.isEmpty else {
      return []
    }
    var children: [String: [OpenCodeChildRow]] = [:]
    var pending = roots
    var seen = Set(roots)
    while !pending.isEmpty {
      let rows = openCodeChildren(of: pending)
      pending = []
      for row in rows where row.archived == nil && seen.insert(row.id).inserted {
        children[row.parent, default: []].append(row)
        pending.append(row.id)
      }
    }
    return Self.flatten(roots, children: children, idle: idle)
  }

  /// Returns the children of `parents` in `children`, depth first, each child before its own.
  static func flatten(_ parents: [String], children: [String: [OpenCodeChildRow]], idle: Bool) -> [AgentSubagent] {
    parents.flatMap { parent in
      (children[parent] ?? []).sorted { ($0.updated ?? 0) < ($1.updated ?? 0) }.flatMap { row -> [AgentSubagent] in
        let own = flatten([row.id], children: children, idle: idle)
        guard idle || row.working || !own.isEmpty else {
          return []
        }
        let subagent = AgentSubagent(
          parent: "opencode:\(parent)", tool: "opencode", id: row.id, title: row.title, agent: row.agent,
          status: row.working ? "working" : "idle", updated: row.updated.map { Date(timeIntervalSince1970: $0 / 1000) })
        return [subagent] + own
      }
    }
  }

  func openCodeChildren(of parents: [String]) -> [OpenCodeChildRow] {
    let list = parents.map { "'\($0.replacingOccurrences(of: "'", with: "''"))'" }.joined(separator: ",")
    let query = """
      select id, parent_id, title, agent, time_updated, time_busy, time_idle, time_archived from session_v2 \
      where parent_id in (\(list))
      """
    guard let data = openCodeRows(query) else {
      return []
    }
    return (try? JSONDecoder().decode([OpenCodeChildRow].self, from: data)) ?? []
  }
}
