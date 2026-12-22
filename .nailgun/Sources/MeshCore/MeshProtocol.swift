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
  /// Returns it as lines for a terminal or an alert, this machine's ending with how the hosts its tunnels open on reach
  /// it as `user`, e.g. `mac: links to box -> ssh jm@localhost -p 2222`; the tunnels that failed, or lead back from
  /// here, on lines of their own.
  public func text(user: String = NSUserName()) -> String {
    let open = (tunnels ?? []).filter { $0.host != nil && $0.port != nil && $0.failure == nil }
    var first = "\(name): " + (links.isEmpty ? "no link" : "links to " + links.joined(separator: ", "))
    if !open.isEmpty {
      first += " -> " + open.map { $0.access(user: user, named: open.count > 1) }.joined(separator: ", ")
    }
    var lines = [first]
    for machine in machines.keys.sorted() where machine != name {
      let peers = machines[machine] ?? []
      lines.append("\(machine): " + (peers.isEmpty ? "no link" : "links to " + peers.joined(separator: ", ")))
    }
    for host in down.keys.sorted() {
      lines.append("\(host): down, \(down[host] ?? "")")
    }
    lines += (tunnels ?? []).filter { !open.contains($0) }.map(\.line)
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

    public init(name: String, summary: String, values: [String]? = nil, optional: Bool = false) {
      self.name = name
      self.summary = summary
      self.values = values
      self.optional = optional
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

  public init(host: String?, port: Int?, mesh: Bool? = nil, failure: String? = nil) {
    self.host = host
    self.port = port
    self.mesh = mesh
    self.failure = failure
  }

  /// How its host reaches this machine through it as `user`, e.g. `ssh jm@localhost -p 2222`, saying on which host when
  /// `named`.
  public func access(user: String, named: Bool) -> String {
    let command = "ssh \(user)@localhost -p \(port.map(String.init) ?? "?")"
    return named ? "\(command) on \(host ?? "this machine")" : command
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
