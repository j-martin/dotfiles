import Foundation

/// A terminal of the `herdr-app ls` output.
public struct HerdrTerminal: Codable, Equatable, Sendable {
  /// Address, e.g. `t4`.
  public var terminal: String
  public var pane: String?
  /// Detected agent, e.g. `claude-code`.
  public var app: String?
  /// e.g. `working`, `done` once finished until seen then `idle`, or `blocked` when the agent waits for input.
  public var status: String?
  /// Name given to the pane.
  public var name: String?

  public init(
    terminal: String, pane: String? = nil, app: String? = nil, status: String? = nil, name: String? = nil
  ) {
    self.terminal = terminal
    self.pane = pane
    self.app = app
    self.status = status
    self.name = name
  }
}

/// A tab of the `herdr-app ls` output.
public struct HerdrTab: Codable, Equatable, Sendable {
  public var name: String?
  public var active: Bool
  public var terminals: [HerdrTerminal]

  public init(name: String? = nil, active: Bool = false, terminals: [HerdrTerminal] = []) {
    self.name = name
    self.active = active
    self.terminals = terminals
  }

  enum CodingKeys: String, CodingKey {
    case name, active, terminals
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.lenientString(.name)
    active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? false
    terminals = try container.decodeIfPresent([HerdrTerminal].self, forKey: .terminals) ?? []
  }
}

/// A space of the `herdr-app ls` output.
public struct HerdrSpace: Codable, Equatable, Sendable {
  public var id: String?
  public var name: String?
  public var machine: String?
  public var directory: String?
  public var active: Bool
  public var tabs: [HerdrTab]

  public init(
    id: String? = nil, name: String? = nil, machine: String? = nil, directory: String? = nil, active: Bool = false,
    tabs: [HerdrTab] = []
  ) {
    self.id = id
    self.name = name
    self.machine = machine
    self.directory = directory
    self.active = active
    self.tabs = tabs
  }

  enum CodingKeys: String, CodingKey {
    case id, name, machine, active, tabs
    case directory = "folder"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.lenientString(.id)
    name = try container.lenientString(.name)
    machine = try container.lenientString(.machine)
    directory = try container.lenientString(.directory)
    active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? false
    tabs = try container.decodeIfPresent([HerdrTab].self, forKey: .tabs) ?? []
  }
}

/// The `herdr-app ls` output.
public struct HerdrLayout: Codable, Equatable, Sendable {
  public var spaces: [HerdrSpace]

  public init(spaces: [HerdrSpace] = []) {
    self.spaces = spaces
  }

  /// Every terminal of every tab of every space, in layout order.
  public var terminals: [HerdrTerminal] {
    return spaces.flatMap { $0.tabs.flatMap(\.terminals) }
  }
}

/// The `herdr-app status` output.
public struct HerdrStatus: Codable, Equatable, Sendable {
  public var focusedPane: String?

  enum CodingKeys: String, CodingKey {
    case focusedPane = "focused_pane"
  }
}

extension KeyedDecodingContainer {
  fileprivate func lenientString(_ key: Key) throws -> String? {
    if let string = try? decodeIfPresent(String.self, forKey: key) {
      return string
    }
    if let number = try? decodeIfPresent(Int.self, forKey: key) {
      return String(number)
    }
    return nil
  }
}

/// The `herdr` keys of `nailgun.yaml`.
public struct HerdrSettings: Decodable, Equatable, Sendable {
  public struct NewAgent: Decodable, Equatable, Sendable {
    public var name: String
    public var argv: [String]

    public init(name: String, argv: [String]) {
      self.name = name
      self.argv = argv
    }
  }

  /// Matched against the agent `herdr-app ls` detects in each terminal.
  public var agentPatterns: [String]
  /// Interval of the focus polling while Herdr is frontmost.
  public var pollSeconds: Double
  /// Agent `sendFileReference` can start in the repository and space of what it prompts about.
  public var newAgent: NewAgent
  /// Whether focusing an agent pauses the media, resumed once the focus leaves the agents (`AgentFocusPause`).
  public var agentFocusPausesMedia = true

  public static let defaults = HerdrSettings(
    agentPatterns: ["claude", "copilot", "opencode"], pollSeconds: 1,
    newAgent: NewAgent(name: "Claude Code", argv: ["claude", "--model", "opus"]))

  public init(agentPatterns: [String], pollSeconds: Double, newAgent: NewAgent) {
    self.agentPatterns = agentPatterns
    self.pollSeconds = pollSeconds
    self.newAgent = newAgent
  }

  enum CodingKeys: String, CodingKey {
    case agentPatterns, pollSeconds, newAgent, agentFocusPausesMedia
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = Self.defaults
    agentPatterns = try container.decodeIfPresent([String].self, forKey: .agentPatterns) ?? defaults.agentPatterns
    pollSeconds = try container.decodeIfPresent(Double.self, forKey: .pollSeconds) ?? defaults.pollSeconds
    newAgent = try container.decodeIfPresent(NewAgent.self, forKey: .newAgent) ?? defaults.newAgent
    agentFocusPausesMedia =
      try container.decodeIfPresent(Bool.self, forKey: .agentFocusPausesMedia) ?? defaults.agentFocusPausesMedia
  }
}
