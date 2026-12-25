import Foundation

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
  /// With `event`: its name, e.g. `media.pause`.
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
  /// How this machine reaches the others through their tunnels open on it, by machine, as an ssh target, e.g.
  /// `jm@localhost:2222`, added by whoever shows the status (`reach(from:here:)`).
  public var reach: [String: String]?
  /// The Herdr state of the machines of the mesh Herdr has, or had until they were out of the mesh, by machine, e.g.
  /// `in Herdr`, added by whoever shows the status.
  public var herdr: [String: String]?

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

  /// Returns it as lines for a terminal or an alert. The mesh links' tunnels open from here are left out, as they
  /// serve the other machines, unless they failed, and so is the tunnel back here.
  public func text() -> String {
    var lines = [line(name, links: links)]
    for machine in machines.keys.sorted() where machine != name {
      lines.append(line(machine, links: machines[machine] ?? []))
    }
    for host in down.keys.sorted() {
      lines.append("\(host): down, \(down[host] ?? "")")
    }
    for (machine, state) in (herdr ?? [:]).sorted(by: { $0.key < $1.key })
    where machine != name && machines[machine] == nil {
      lines.append("\(machine): \(state)")
    }
    lines += (tunnels ?? []).filter { $0.host != nil && ($0.mesh != true || $0.failure != nil) }.map(\.line)
    return lines.joined(separator: "\n")
  }

  private func line(_ machine: String, links: [String]) -> String {
    let line = "\(machine): " + (links.isEmpty ? "no link" : "links to " + links.joined(separator: ", "))
    return herdr?[machine].map { "\(line), \($0)" } ?? line
  }

  /// Returns how this machine, `here`, reaches the others through their tunnels open on it, as the machines answered
  /// `MeshRouter.accessEvent` with `replies`: by machine, as an ssh target, e.g. `jm@localhost:2222`.
  public static func reach(from replies: [MeshMessage], here: String) -> [String: String] {
    var reach: [String: String] = [:]
    for reply in replies where reply.kind == .reply {
      let tunnels = (reply.arguments ?? []).compactMap {
        try? JSONDecoder().decode(SSHTunnel.self, from: Data($0.utf8))
      }
      if let tunnel = tunnels.first(where: { $0.machine == here && $0.port != nil && $0.failure == nil }),
        let port = tunnel.port
      {
        reach[reply.from] = (tunnel.user.map { "\($0)@" } ?? "") + "localhost:\(port)"
      }
    }
    return reach
  }
  /// Returns the tunnels every machine answering `MeshRouter.accessEvent` with `replies` has open on another machine
  /// of the mesh, its hub, by machine, the first open one of each: how any machine reaches it, through its hub.
  public static func routes(from replies: [MeshMessage]) -> [String: MeshRoute] {
    var routes: [String: MeshRoute] = [:]
    for reply in replies where reply.kind == .reply && routes[reply.from] == nil {
      for argument in reply.arguments ?? [] {
        guard let tunnel = try? JSONDecoder().decode(SSHTunnel.self, from: Data(argument.utf8)),
          tunnel.failure == nil, let hub = tunnel.machine, let port = tunnel.port, hub != reply.from
        else {
          continue
        }
        routes[reply.from] = MeshRoute(hub: hub, port: port, user: tunnel.user, hostKey: tunnel.hostKey)
        break
      }
    }
    return routes
  }

  /// Returns the host keys of the ssh servers the tunnels of `reach(from:here:)` lead to, by their ssh target.
  public static func hostKeys(from replies: [MeshMessage], here: String) -> [String: String] {
    var keys: [String: String] = [:]
    for reply in replies where reply.kind == .reply {
      for argument in reply.arguments ?? [] {
        guard let tunnel = try? JSONDecoder().decode(SSHTunnel.self, from: Data(argument.utf8)),
          tunnel.machine == here, tunnel.failure == nil, let port = tunnel.port, let key = tunnel.hostKey
        else {
          continue
        }
        keys[(tunnel.user.map { "\($0)@" } ?? "") + "localhost:\(port)"] = key
      }
    }
    return keys
  }

}

/// How a machine is reached through its reverse tunnel open on another machine, its hub: on the hub's `127.0.0.1` at
/// `port`, as `user`, its ssh server's `hostKey`.
public struct MeshRoute: Equatable, Sendable {
  public var hub: String
  public var port: Int
  public var user: String?
  public var hostKey: String?

  public init(hub: String, port: Int, user: String? = nil, hostKey: String? = nil) {
    self.hub = hub
    self.port = port
    self.user = user
    self.hostKey = hostKey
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
    var reachable = links.filter { seen.contains($0.key) }
    for machine in seen where reachable[machine] == nil {
      // Known only as another machine's peer, until it tells its own links.
      reachable[machine] = []
    }
    reachable[origin] = links[origin] ?? []
    return reachable
  }
}

/// An event a machine handles, as it describes it to the others (`MeshRouter.eventsEvent`), e.g. for an app to offer
/// it with its arguments.
public struct MeshEventInfo: Codable, Equatable, Sendable {
  /// An argument of the event, in order.
  public struct Argument: Codable, Equatable, Sendable {
    public var name: String
    public var summary: String
    /// The values it takes, nil when it takes any text.
    public var values: [String]?
    public var optional: Bool
    /// The event of the same machine replying the values it takes, one a line (see `value(ofListed:)`), nil when
    /// none lists them, e.g. `jobs.list` for the job `jobs.run` runs.
    public var listedBy: String?
    /// The arguments to send `listedBy`, e.g. `input` to list the input devices.
    public var listedWith: [String]?

    public init(
      name: String, summary: String, values: [String]? = nil, optional: Bool = false, listedBy: String? = nil,
      listedWith: [String]? = nil
    ) {
      self.name = name
      self.summary = summary
      self.values = values
      self.optional = optional
      self.listedBy = listedBy
      self.listedWith = listedWith
    }

    /// The value a line of a listing event stands for: the line before its ` · `, which describes it, without the
    /// `✓ ` marking the current one, e.g. `backup` for `✓ backup · daily at 3:00`.
    public static func value(ofListed line: String) -> String {
      var value = line.components(separatedBy: " · ").first ?? line
      if value.hasPrefix("✓ ") {
        value.removeFirst(2)
      }
      return value.trimmingCharacters(in: .whitespaces)
    }
  }

  public var event: String
  public var summary: String
  public var arguments: [Argument]
  /// What it replies, nil when it replies nothing worth waiting for.
  public var reply: String?
  /// False for the event of a `mesh` command, e.g. the dotfiles sync, which an app does not offer to send.
  public var offered: Bool?

  public init(
    event: String, summary: String, arguments: [Argument] = [], reply: String? = nil, offered: Bool? = nil
  ) {
    self.event = event
    self.summary = summary
    self.arguments = arguments
    self.reply = reply
    self.offered = offered
  }

  /// Returns it as a reply argument.
  public func argument() -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
  }

  /// Returns the event a reply argument describes, nil when it describes none.
  public static func parse(_ argument: String) -> MeshEventInfo? {
    return try? JSONDecoder().decode(MeshEventInfo.self, from: Data(argument.utf8))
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

/// A reverse tunnel open here: to `host` (`sshr <host>`) on `port` there, or, without a host, the tunnel back here
/// another machine opened, on `port` here.
public struct SSHTunnel: Codable, Equatable, Sendable {
  public var host: String?
  public var port: Int?
  /// Whether the mesh link to the host carries it (its `reversePort`), rather than `sshr <host>`.
  public var mesh: Bool?
  /// Why it could not open, e.g. the port taken there.
  public var failure: String?
  /// The mesh name of the machine it opens on, when a mesh link carries it.
  public var machine: String?
  /// The user that machine signs in here as through it.
  public var user: String?
  /// The public host key of the ssh server it leads to, e.g. `ssh-ed25519 AAAA…`, for that machine to trust it.
  public var hostKey: String?

  public init(
    host: String?, port: Int?, mesh: Bool? = nil, failure: String? = nil, machine: String? = nil, user: String? = nil,
    hostKey: String? = nil
  ) {
    self.host = host
    self.port = port
    self.mesh = mesh
    self.failure = failure
    self.machine = machine
    self.user = user
    self.hostKey = hostKey
  }

  /// One line, e.g. `sshr to jmbp: open on port 2223 there`.
  public var line: String {
    let port = self.port.map { "port \($0)" } ?? "an unknown port"
    guard let host else {
      return "sshr back here: open on \(port), `sshr` goes back"
    }
    let link = mesh == true ? " (mesh link)" : ""
    if let failure {
      return "sshr to \(host): \(port) not open there\(link), \(failure)"
    }
    return "sshr to \(host): open on \(port) there\(link)"
  }
}
