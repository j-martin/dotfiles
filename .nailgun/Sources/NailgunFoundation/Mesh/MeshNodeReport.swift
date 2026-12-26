import Foundation
import MeshCore
import Yams

/// Everything this machine knows of each machine of the mesh, as `mesh status` prints it: its links, why it is down,
/// its addresses, how it is reached, its build, its Herdr state and the events it handles.
public struct MeshNodeReport: Codable, Equatable, Sendable {
  /// One machine.
  public struct Node: Codable, Equatable, Sendable {
    public var here: Bool
    /// `up`, else `down` with `reason`.
    public var state: String
    public var reason: String?
    /// The machines it links to.
    public var links: [String]?
    /// The ssh destinations of its host in the setting, its first one before the others.
    public var destinations: [String]?
    /// Its host names and addresses, as it told them.
    public var addresses: [String]?
    /// The ssh target reaching it through its tunnel open here.
    public var reach: String?
    public var herdr: String?
    public var os: String?
    public var arch: String?
    public var glibc: String?
    /// The dotfiles commit of its nailgun.
    public var commit: String?
    /// Whether a rebuild waits for the end of a mesh sync there.
    public var rebuildPending: Bool?
    /// The events it handles, sorted.
    public var events: [String]?
  }

  public var name: String
  public var nodes: [String: Node]
  /// The reverse tunnels open here.
  public var tunnels: [SSHTunnel]?

  /// Gathers it from the node's `status`, the hosts of the setting, the addresses learned, each machine's events and
  /// build (`MeshBinaries.Platform`).
  public init(
    status: MeshStatus, hosts: [MeshSettings.Host], learned: [String: [String]], events: [String: Set<String>],
    builds: [String: MeshBinaries.Platform]
  ) {
    name = status.name
    tunnels = status.tunnels.flatMap { $0.isEmpty ? nil : $0 }
    let shortName = { (host: String) in String(host.split(separator: ".").first ?? Substring(host)) }
    var names = Set(status.machines.keys).union(status.down.keys.map(shortName)).union(hosts.map(\.name))
    names.insert(status.name)
    nodes = [:]
    for name in names {
      let host = hosts.first { $0.name == name }
      let down = status.machines[name] == nil ? status.down.first { shortName($0.key) == name }?.value : nil
      let build = builds[name]
      nodes[name] = Node(
        here: name == status.name,
        state: status.machines[name] != nil || name == status.name ? "up" : "down",
        reason: down,
        links: status.machines[name].flatMap { $0.isEmpty ? nil : $0.sorted() },
        destinations: host.map { [$0.destination] + $0.alternatives },
        addresses: learned[name].flatMap { $0.isEmpty ? nil : $0 },
        reach: status.reach?[name], herdr: status.herdr?[name],
        os: build?.os, arch: build?.arch, glibc: build?.glibc,
        commit: build.flatMap { $0.commit.isEmpty ? nil : $0.commit },
        rebuildPending: build?.pending,
        events: events[name].flatMap { $0.isEmpty ? nil : $0.sorted() })
    }
  }

  /// Returns it as YAML, the machines by name.
  public func yaml() throws -> String {
    let encoder = YAMLEncoder()
    encoder.options.sortKeys = true
    return try encoder.encode(self)
  }
}
