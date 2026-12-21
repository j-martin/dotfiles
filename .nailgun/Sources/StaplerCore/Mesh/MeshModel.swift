import Foundation
import Yams

/// The `mesh` setting of `nailgun.yaml`, in the private file as it names the hosts: this machine's name in the mesh
/// and the hosts it connects to over ssh, each with this machine's key for it (see `SSHHostKey`).
public struct MeshSettings: Decodable, Equatable, Sendable {
  /// A machine of the mesh this one connects to.
  public struct Host: Decodable, Equatable, Sendable {
    /// Its name in the mesh, the `name` its own setting gives it (else its short host name).
    public var name: String
    /// The ssh destination, e.g. an alias of `~/.ssh/config` holding a jump host; `name` by default.
    public var destination: String
    /// More ssh options, e.g. `["-p", "2200"]`.
    public var options: [String]
    /// What ssh runs there, bridging the connection to the mesh node there.
    public var command: String
    /// The port `ssh reverse` (sshr) opens on it for the way back here, `SSHReverse.defaultPort` by default: each
    /// machine opening a tunnel to the same host needs its own.
    public var reversePort: Int?

    public static let defaultCommand = "~/bin/stapler daemon mesh serve"

    /// Returns the arguments of the ssh linking to it, after `connectOptions` (its key's): with a `reversePort`, the
    /// link also forwards that port there to ssh here, and saves it there for `sshr` (`SSHReverse.back`) as `user`.
    public func linkArguments(connectOptions: [String], user: String) -> [String] {
      var arguments =
        connectOptions + [
          "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15",
          "-o", "ServerAliveCountMax=3",
        ]
      guard let reversePort else {
        return arguments + [destination, command]
      }
      arguments += ["-R", "\(reversePort):127.0.0.1:22", destination]
      let save = "mkdir -p ~/.cache && echo \(Shell.quote("\(reversePort) \(user)")) > ~/.cache/sshr-back"
      return arguments + ["\(save); exec \(command)"]
    }

    /// Returns the line of ssh's `errors` saying the reverse port could not be opened, e.g. taken there.
    public static func forwardFailure(_ errors: String) -> String? {
      return errors.split(separator: "\n").first { $0.contains("forwarding failed") }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public init(
      name: String, destination: String? = nil, options: [String] = [], command: String? = nil,
      reversePort: Int? = nil
    ) {
      self.name = name
      self.destination = destination ?? name
      self.options = options
      self.command = command ?? Self.defaultCommand
      self.reversePort = reversePort
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        name: try container.decode(String.self, forKey: .name),
        destination: try container.decodeIfPresent(String.self, forKey: .destination),
        options: try container.decodeIfPresent([String].self, forKey: .options) ?? [],
        command: try container.decodeIfPresent(String.self, forKey: .command),
        reversePort: try container.decodeIfPresent(Int.self, forKey: .reversePort))
    }

    private enum CodingKeys: String, CodingKey {
      case name, destination, options, command, reversePort
    }
  }

  /// This machine's name, its short host name in lowercase by default.
  public var name: String
  public var hosts: [Host]

  public init(name: String? = nil, hosts: [Host] = []) {
    self.name = name ?? Self.defaultName()
    self.hosts = hosts
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      name: try container.decodeIfPresent(String.self, forKey: .name),
      hosts: try container.decodeIfPresent([Host].self, forKey: .hosts) ?? [])
  }

  private enum CodingKeys: String, CodingKey {
    case name, hosts
  }

  /// The setting's key in `nailgun.yaml`.
  public static let settingKey = "mesh"
  /// Where the node of this machine listens, for `mesh serve`, `mesh status` and `mesh send`.
  public static let socketPath = Paths.expand("~/.local/share/nailgun/mesh.sock")

  /// Returns this machine's short host name in lowercase.
  public static func defaultName() -> String {
    return String(MachineEnv.hostName().split(separator: ".").first ?? "").lowercased()
  }

  /// Returns the setting of `paths`, nil when there is none; an invalid one throws.
  public static func load(paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath]) throws
    -> MeshSettings?
  {
    var errors: [String] = []
    let settings = YAMLSettings.merged(paths: paths) { path, error in errors.append("\(path): \(error)") }
    guard errors.isEmpty else {
      throw MeshFailure(description: "Could not read the settings, " + errors.joined(separator: ", "))
    }
    guard let node = settings[settingKey] else {
      return nil
    }
    do {
      return try YAMLDecoder().decode(MeshSettings.self, from: node)
    } catch {
      throw MeshFailure(description: "Invalid \(settingKey) setting: \(error)")
    }
  }
}

public struct MeshFailure: Error, CustomStringConvertible {
  public var description: String

  public init(description: String) {
    self.description = description
  }
}

/// A line of the mesh protocol, JSON. A `hello` opens a link, telling the machine and its links; `peers` tells a
/// machine's links to every machine; an `event` asks every other machine (or the one it is `to`) to do something, e.g.
/// pause, each able to `reply`; `status` asks the node for its `MeshStatus`; a `request` from a `mesh` command sends
/// its event to every other machine (or the one it is `to`), the node writing back each reply, then `done`. While it
/// handles an event, a machine may send `output` (text to show) and `prompt` (a `PromptRequest` line) to the machine
/// that sent it, which writes them to its command, the command's `answer` (a `PromptAnswer` line) going back. Every
/// message but `hello`, `status`, `request` and `done` goes to every machine: each node passes on what it did not see
/// yet.
public struct MeshMessage: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case hello, peers, event, reply, status, request, done, output, prompt, answer
  }

  public var kind: Kind
  public var id: String
  /// The machine it comes from.
  public var from: String
  /// With `hello` and `peers`: the machines `from` has a link to.
  public var peers: [String]?
  /// With `event`: its name, e.g. `audio.pause`.
  public var event: String?
  /// With `event` and `reply`.
  public var arguments: [String]?
  /// With `reply`, `output` and `prompt`: the id of the event, and the machine that sent it; with `answer`: the id of
  /// the prompt, and the machine that asked. With `event` and `request`: the one machine it is for, every other when nil.
  public var replyTo: String?
  public var to: String?

  public init(
    kind: Kind, from: String, id: String = UUID().uuidString, peers: [String]? = nil, event: String? = nil,
    arguments: [String]? = nil, replyTo: String? = nil, to: String? = nil
  ) {
    self.kind = kind
    self.id = id
    self.from = from
    self.peers = peers
    self.event = event
    self.arguments = arguments
    self.replyTo = replyTo
    self.to = to
  }

  /// Returns it as a line, its newline included.
  public func line() -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return ((try? encoder.encode(self)) ?? Data()) + Data("\n".utf8)
  }

  /// Returns the message of `line`, nil when it is not one.
  public static func parse(_ line: Data) -> MeshMessage? {
    return try? JSONDecoder().decode(MeshMessage.self, from: line)
  }
}

/// What a node knows of the mesh, as `mesh status` prints it.
public struct MeshStatus: Codable, Equatable, Sendable {
  /// This machine's name.
  public var name: String
  /// The machines this one has a link to.
  public var links: [String]
  /// The links of every machine reachable, this one's included.
  public var machines: [String: [String]]
  /// The hosts of the setting with no link, and why, e.g. their key missing.
  public var down: [String: String]
  /// The reverse tunnels open here (`sshr`), added by whoever shows the status: the node does not know them.
  public var tunnels: [SSHTunnel]?

  public init(name: String, links: [String], machines: [String: [String]], down: [String: String]) {
    self.name = name
    self.links = links
    self.machines = machines
    self.down = down
  }

  /// Returns the hosts of the setting down that no machine reachable stands for, their name before its first `.`
  /// (`jmbp1624.local` is `jmbp1624`), with why: the machines a sync cannot reach.
  public var unreached: [String: String] {
    return down.filter { host, _ in
      let short = host.split(separator: ".").first.map(String.init) ?? host
      return machines[host] == nil && machines[short] == nil
    }
  }

  /// Returns it as lines for a terminal or an alert.
  public func text() -> String {
    var lines = ["\(name): " + (links.isEmpty ? "no link" : "links to " + links.joined(separator: ", "))]
    for machine in machines.keys.sorted() where machine != name {
      let peers = machines[machine] ?? []
      lines.append("\(machine): " + (peers.isEmpty ? "no link" : "links to " + peers.joined(separator: ", ")))
    }
    for host in down.keys.sorted() {
      lines.append("\(host): down, \(down[host] ?? "")")
    }
    if let tunnels {
      lines += tunnels.isEmpty ? ["sshr: no tunnel open"] : tunnels.map(\.line)
    }
    return lines.joined(separator: "\n")
  }
}

/// The links of each machine, as their `hello` and `peers` told, to know which machines are reachable.
public struct MeshGraph: Equatable, Sendable {
  public private(set) var links: [String: [String]] = [:]

  public init() {}

  /// Records the links of `machine`.
  public mutating func update(_ machine: String, links peers: [String]) {
    links[machine] = Array(Set(peers)).sorted()
  }

  /// Returns the links of the machines reachable from `origin`, its own included.
  public func reachable(from origin: String) -> [String: [String]] {
    var seen: Set<String> = [origin]
    var queue = [origin]
    while let machine = queue.popLast() {
      for peer in links[machine] ?? [] where !seen.contains(peer) {
        seen.insert(peer)
        queue.append(peer)
      }
    }
    return links.filter { seen.contains($0.key) }.merging([origin: links[origin] ?? []]) { _, own in own }
  }
}

/// The ids of the messages seen lately, so each is handled and passed on once though it comes by several links.
public struct MeshSeen: Sendable {
  private var ids: Set<String> = []
  private var order: [String] = []
  private let capacity: Int

  public init(capacity: Int = 2000) {
    self.capacity = capacity
  }

  /// Records `id`, returning whether it is new.
  public mutating func insert(_ id: String) -> Bool {
    guard ids.insert(id).inserted else {
      return false
    }
    order.append(id)
    if order.count > capacity {
      ids.remove(order.removeFirst())
    }
    return true
  }
}
