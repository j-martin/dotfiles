import Foundation
import Yams

/// A live agent prompts are buffered for: its `hc` terminal, the pid of its agent, the name of its terminal, its
/// directory and its program.
public struct PromptAgent: Equatable, Sendable {
  /// e.g. `t4`.
  public var address: String
  public var pid: Int?
  public var name: String?
  public var cwd: String?
  /// e.g. `claude-code`.
  public var program: String?

  /// Returns an agent.
  public init(address: String, pid: Int?, name: String?, cwd: String? = nil, program: String? = nil) {
    self.address = address
    self.pid = pid
    self.name = name
    self.cwd = cwd
    self.program = program
  }

  /// Returns the agent a Herdr terminal runs as its buffers know it: the pid of its foreground program, else the
  /// terminal's, its name, live directory and the agent Herdr shows, e.g. `claude-code`.
  public static func of(_ terminal: HcCoreTerminal) -> PromptAgent {
    let details = terminal.details
    return PromptAgent(
      address: terminal.address, pid: details.foreground?.pid ?? details.pid, name: details.name, cwd: details.liveCwd,
      program: terminal.status?.app)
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

  /// The agent of a group, as it was when its prompts were added.
  public struct Agent: Codable, Equatable, Sendable {
    public var pid: Int?
    public var cwd: String
    /// Its program, e.g. `claude-code`.
    public var name: String
    /// Matches the agent when its pid is gone or no longer an agent's: its terminal's name, else its address.
    public var session: String

    /// Returns an agent.
    public init(pid: Int?, cwd: String = "", name: String = "", session: String) {
      self.pid = pid
      self.cwd = cwd
      self.name = name
      self.session = session
    }

    /// Returns the agent of a group for the live `agent`.
    public init(_ agent: PromptAgent) {
      self.init(pid: agent.pid, cwd: agent.cwd ?? "", name: agent.program ?? "", session: agent.sessionName)
    }

    enum CodingKeys: String, CodingKey {
      case pid, cwd, name, session
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      pid = try container.decodeIfPresent(Int.self, forKey: .pid)
      cwd = try container.decodeIfPresent(String.self, forKey: .cwd) ?? ""
      name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
      session = try container.decodeIfPresent(String.self, forKey: .session) ?? ""
    }
  }

  /// The prompts of one agent.
  public struct Group: Codable, Equatable, Sendable {
    public var agent: Agent
    public var prompts: [Prompt]
    /// Whether its unsent prompts are sent once its agent is idle or done (`PromptBufferFile.submitIdle`).
    public var submitWhenIdle = false

    /// Returns a group.
    public init(agent: Agent, prompts: [Prompt]) {
      self.agent = agent
      self.prompts = prompts
    }

    /// The prompts not sent yet, in order.
    public var unsent: [Prompt] {
      return prompts.filter { $0.sentAt.isEmpty }
    }

    /// Returns whether its agent is the live `agent`: same pid, or same session name or address.
    public func matches(_ live: PromptAgent) -> Bool {
      if let pid = live.pid, agent.pid == pid {
        return true
      }
      return [live.sessionName, live.address].contains(agent.session)
    }

    enum CodingKeys: String, CodingKey {
      case agent, prompts, submitWhenIdle, agentPid, sessionName
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      prompts = try container.decodeIfPresent([Prompt].self, forKey: .prompts) ?? []
      submitWhenIdle = try container.decodeIfPresent(Bool.self, forKey: .submitWhenIdle) ?? false
      if let agent = try container.decodeIfPresent(Agent.self, forKey: .agent) {
        self.agent = agent
        return
      }
      agent = Agent(
        pid: try container.decodeIfPresent(Int.self, forKey: .agentPid),
        session: try container.decodeIfPresent(String.self, forKey: .sessionName) ?? "")
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      try container.encode(agent, forKey: .agent)
      try container.encode(prompts, forKey: .prompts)
      if submitWhenIdle {
        try container.encode(true, forKey: .submitWhenIdle)
      }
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
    if let pid = agent.pid, let index = groups.firstIndex(where: { $0.agent.pid == pid }) {
      return index
    }
    return groups.firstIndex { $0.matches(agent) }
  }

  /// Returns the indices of the orphaned groups: those holding unsent prompts whose agent is none of the `live` ones.
  public func orphans(live: [PromptAgent]) -> [Int] {
    return groups.indices.filter { index in
      !groups[index].unsent.isEmpty && !live.contains { groups[index].matches($0) }
    }
  }

  /// Appends `prompt` to the group of `agent`, started when it has none, and keeps the group on its agent as it is now.
  public mutating func add(_ prompt: String, source: [String: String], for agent: PromptAgent, at date: Date) {
    let entry = Prompt(createdAt: Self.timestamp(date), source: source, prompt: prompt)
    guard let index = group(for: agent) else {
      groups.append(Group(agent: Agent(agent), prompts: [entry]))
      return
    }
    groups[index].prompts.append(entry)
    var known = Agent(agent)
    known.pid = agent.pid ?? groups[index].agent.pid
    known.cwd = known.cwd.isEmpty ? groups[index].agent.cwd : known.cwd
    known.name = known.name.isEmpty ? groups[index].agent.name : known.name
    groups[index].agent = known
  }

  /// Removes the unsent prompts of the group at `index`, and the group once it holds none.
  public mutating func discardUnsent(group index: Int) {
    groups[index].prompts.removeAll { $0.sentAt.isEmpty }
    groups[index].submitWhenIdle = false
    if groups[index].prompts.isEmpty {
      groups.remove(at: index)
    }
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
    if groups[index].unsent.isEmpty {
      groups[index].submitWhenIdle = false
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
