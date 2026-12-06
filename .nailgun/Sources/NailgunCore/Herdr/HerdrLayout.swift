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
  public var folder: String?
  public var active: Bool
  public var tabs: [HerdrTab]

  public init(
    id: String? = nil, name: String? = nil, machine: String? = nil, folder: String? = nil, active: Bool = false,
    tabs: [HerdrTab] = []
  ) {
    self.id = id
    self.name = name
    self.machine = machine
    self.folder = folder
    self.active = active
    self.tabs = tabs
  }

  enum CodingKeys: String, CodingKey {
    case id, name, machine, folder, active, tabs
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.lenientString(.id)
    name = try container.lenientString(.name)
    machine = try container.lenientString(.machine)
    folder = try container.lenientString(.folder)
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

/// A terminal of the `hc ls --json` output.
public struct HcTerminal: Codable, Equatable, Sendable {
  /// e.g. `t4`.
  public var address: String
  /// Program detected by `hc ls`, e.g. `copilot` or `zsh`.
  public var agent: String?
  /// Folder it was started in.
  public var cwd: String?
  /// Address of the agent that started this sub-agent.
  public var parent: String?
  /// e.g. `live`.
  public var state: String?
  /// e.g. `working` or `done`.
  public var status: String?
  /// Herdr space and tab, e.g. `dotfiles / 1`.
  public var location: String?

  public init(
    address: String, agent: String? = nil, cwd: String? = nil, parent: String? = nil, state: String? = "live",
    status: String? = nil, location: String? = nil
  ) {
    self.address = address
    self.agent = agent
    self.cwd = cwd
    self.parent = parent
    self.state = state
    self.status = status
    self.location = location
  }

  enum CodingKeys: String, CodingKey {
    case address, agent, cwd, parent, state, status
    case location = "where"
  }
}

/// The `hc ls --json` output.
public struct HcList: Codable, Equatable, Sendable {
  public var terminals: [HcTerminal]
}

/// The `hc get <address> --json` output.
public struct HcDetails: Codable, Equatable, Sendable {
  public struct Foreground: Codable, Equatable, Sendable {
    public var cwd: String?
    public var argv: [String]?
    public var pid: Int?
  }

  public var cwd: String?
  public var createdMs: Int?
  public var foreground: Foreground?
  /// The pid of the terminal's own program, e.g. its shell.
  public var pid: Int?
  public var name: String?
  public var labels: [String: String]?

  enum CodingKeys: String, CodingKey {
    case cwd, foreground, pid, name, labels
    case createdMs = "created_ms"
  }

  /// Returns the live working directory of the foreground process, e.g. what its shell is in after a `cd`, else the
  /// directory the terminal was started in.
  public var liveCwd: String? {
    if let live = foreground?.cwd, !live.isEmpty {
      return live
    }
    return cwd
  }

  /// Returns the live folder, then the start folder when another.
  public var folders: [String] {
    var folders: [String] = []
    for folder in [liveCwd, cwd] {
      if let folder, !folder.isEmpty, folder != folders.first {
        folders.append(folder)
      }
    }
    return folders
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
  /// Agent `sendFileReference` can start in the repo and space of what it prompts about.
  public var newAgent: NewAgent

  public static let defaults = HerdrSettings(
    agentPatterns: ["claude", "copilot"], pollSeconds: 1,
    newAgent: NewAgent(name: "Claude Code", argv: ["claude", "--model", "opus"]))

  public init(agentPatterns: [String], pollSeconds: Double, newAgent: NewAgent) {
    self.agentPatterns = agentPatterns
    self.pollSeconds = pollSeconds
    self.newAgent = newAgent
  }

  enum CodingKeys: String, CodingKey {
    case agentPatterns, pollSeconds, newAgent
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = Self.defaults
    agentPatterns = try container.decodeIfPresent([String].self, forKey: .agentPatterns) ?? defaults.agentPatterns
    pollSeconds = try container.decodeIfPresent(Double.self, forKey: .pollSeconds) ?? defaults.pollSeconds
    newAgent = try container.decodeIfPresent(NewAgent.self, forKey: .newAgent) ?? defaults.newAgent
  }
}
