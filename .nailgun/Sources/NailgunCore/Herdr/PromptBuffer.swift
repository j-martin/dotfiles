import Foundation
import Yams

/// An agent prompts are buffered for: its `hc` terminal, the pid of its agent and the name of its terminal.
public struct PromptAgent: Equatable, Sendable {
  /// e.g. `t4`.
  public var address: String
  public var pid: Int?
  public var name: String?

  /// Returns an agent.
  public init(address: String, pid: Int?, name: String?) {
    self.address = address
    self.pid = pid
    self.name = name
  }

  /// The name its group falls back on once the pid is gone: the terminal's name, else its address.
  public var sessionName: String {
    if let name, !name.isEmpty {
      return name
    }
    return address
  }
}

/// The prompts buffered in a space's `prompts.yaml`, grouped by agent, to send each agent its unsent ones at once.
public struct PromptBuffer: Codable, Equatable, Sendable {
  /// The file of the space holding the buffer.
  public static let file = "prompts.yaml"

  /// A buffered prompt.
  public struct Prompt: Codable, Equatable, Sendable {
    /// RFC 3339.
    public var createdAt: String
    /// What the app it was typed about told, e.g. its file and line.
    public var source: [String: String]
    public var prompt: String
    /// RFC 3339, empty until sent.
    public var sentAt: String

    /// Returns a prompt.
    public init(createdAt: String, source: [String: String], prompt: String, sentAt: String = "") {
      self.createdAt = createdAt
      self.source = source
      self.prompt = prompt
      self.sentAt = sentAt
    }

    enum CodingKeys: String, CodingKey {
      case createdAt, source, prompt, sentAt
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
      source = try container.decodeIfPresent([String: String].self, forKey: .source) ?? [:]
      prompt = try container.decode(String.self, forKey: .prompt)
      sentAt = try container.decodeIfPresent(String.self, forKey: .sentAt) ?? ""
    }
  }

  /// The prompts of one agent.
  public struct Group: Codable, Equatable, Sendable {
    public var agentPid: Int?
    /// Matches the agent when its pid is gone or no longer an agent's.
    public var sessionName: String
    public var prompts: [Prompt]

    /// Returns a group.
    public init(agentPid: Int?, sessionName: String, prompts: [Prompt]) {
      self.agentPid = agentPid
      self.sessionName = sessionName
      self.prompts = prompts
    }

    /// The prompts not sent yet, in order.
    public var unsent: [Prompt] {
      return prompts.filter { $0.sentAt.isEmpty }
    }
  }

  public var groups: [Group]

  /// Returns a buffer.
  public init(groups: [Group] = []) {
    self.groups = groups
  }

  /// Returns the buffer file of the space at `path`.
  public static func path(inSpace path: String) -> String {
    return path + "/" + file
  }

  /// Returns the buffer `text` holds, a YAML list of groups, empty when blank.
  public static func parse(_ text: String) throws -> PromptBuffer {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return PromptBuffer()
    }
    return PromptBuffer(groups: try YAMLDecoder().decode([Group].self, from: text))
  }

  /// Returns the buffer as the YAML list of its groups.
  public func yaml() throws -> String {
    return try YAMLEncoder().encode(groups)
  }

  /// Returns the index of the group of `agent`: the one with its pid, else the one with its session name or address.
  public func group(for agent: PromptAgent) -> Int? {
    if let pid = agent.pid, let index = groups.firstIndex(where: { $0.agentPid == pid }) {
      return index
    }
    return groups.firstIndex { [agent.sessionName, agent.address].contains($0.sessionName) }
  }

  /// Appends `prompt` to the group of `agent`, started when it has none, and keeps the group on its current pid.
  public mutating func add(_ prompt: String, source: [String: String], for agent: PromptAgent, at date: Date) {
    let entry = Prompt(createdAt: Self.timestamp(date), source: source, prompt: prompt)
    guard let index = group(for: agent) else {
      groups.append(Group(agentPid: agent.pid, sessionName: agent.sessionName, prompts: [entry]))
      return
    }
    groups[index].prompts.append(entry)
    groups[index].agentPid = agent.pid ?? groups[index].agentPid
  }

  /// Stamps the first `count` unsent prompts of the group at `index`, every one when nil, as sent at `date`: those
  /// sent, leaving alone the ones added since.
  public mutating func markSent(group index: Int, count: Int? = nil, at date: Date) {
    let stamp = Self.timestamp(date)
    var left = count ?? groups[index].prompts.count
    for prompt in groups[index].prompts.indices where left > 0 && groups[index].prompts[prompt].sentAt.isEmpty {
      groups[index].prompts[prompt].sentAt = stamp
      left -= 1
    }
  }

  /// Returns the single message sending `prompts`: each one, separated by a blank line.
  public static func message(_ prompts: [Prompt]) -> String {
    return prompts.map(\.prompt).joined(separator: "\n\n")
  }

  /// Returns `date` in RFC 3339, in UTC.
  public static func timestamp(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.string(from: date)
  }
}
