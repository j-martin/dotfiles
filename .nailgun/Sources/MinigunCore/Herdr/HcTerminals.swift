import Foundation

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

/// A terminal as Herdr core's socket API gives it in `terminal.list` and `terminal.get`: what `hc get` prints, and
/// what `hc ls` derives its row from.
public struct HcCoreTerminal: Decodable, Equatable, Sendable {
  /// What the program says it is doing, e.g. `claude-code` `working`.
  public struct Status: Decodable, Equatable, Sendable {
    public var app: String?
    public var state: String?
  }

  public var address: String
  public var parent: String?
  public var state: String?
  public var status: Status?
  public var details: HcDetails

  enum CodingKeys: String, CodingKey {
    case address, parent, state, status
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    address = try container.decode(String.self, forKey: .address)
    parent = try container.decodeIfPresent(String.self, forKey: .parent)
    state = try container.decodeIfPresent(String.self, forKey: .state)
    status = try? container.decodeIfPresent(Status.self, forKey: .status)
    details = try HcDetails(from: decoder)
  }

  /// Its `hc ls` row: the program is the one it says it is, else the one it started, e.g. `claude` rather than the
  /// version Claude Code names its process after.
  public var terminal: HcTerminal {
    let started = details.foreground?.argv?.first.map { ($0 as NSString).lastPathComponent }
    return HcTerminal(
      address: address, agent: status?.app ?? started ?? details.foreground?.name, cwd: details.cwd, parent: parent,
      state: state, status: status?.state, location: details.labels?["where"])
  }
}

/// The `terminal.list` answer of Herdr core's socket API.
public struct HcCoreList: Decodable, Equatable, Sendable {
  public var terminals: [HcCoreTerminal]
}

/// The `hc get <address> --json` output.
public struct HcDetails: Codable, Equatable, Sendable {
  public struct Foreground: Codable, Equatable, Sendable {
    public var cwd: String?
    public var argv: [String]?
    public var pid: Int?
    /// Its name as the OS has it, e.g. `node`, or the version Claude Code names its process after.
    public var name: String?
  }

  public var cwd: String?
  public var createdMs: Int?
  public var foreground: Foreground?
  /// The pid of the terminal's own program, e.g. its shell.
  public var pid: Int?
  public var name: String?
  public var labels: [String: String]?
  /// Its size in cells, as the window showing it last set it.
  public var cols: Int?
  public var rows: Int?

  enum CodingKeys: String, CodingKey {
    case cwd, foreground, pid, name, labels, cols, rows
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
