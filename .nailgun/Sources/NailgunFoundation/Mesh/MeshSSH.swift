import Foundation

/// How `mesh ssh` opens a shell on another machine of the mesh: through the machine's tunnel open here when its node
/// has one (`MeshStatus.reach`, the reverse port of its link), else, for a host of the setting, through its
/// destination with the key of the mesh (`SSHHostKey`).
public enum MeshSSH {
  /// A machine to open a shell on, and the arguments of the ssh reaching it, before any command.
  public struct Target: Equatable, Sendable {
    public var machine: String
    /// Where it is reached, e.g. `box.local` or `jm@127.0.0.1:2222`.
    public var address: String
    public var arguments: [String]

    public init(machine: String, address: String, arguments: [String]) {
      self.machine = machine
      self.address = address
      self.arguments = arguments
    }

    /// The row of the picker showing it, e.g. `box  (box.local)`.
    public var label: String {
      return "\(machine)  (\(address))"
    }
  }

  /// Returns the machines of `reach` (machine to ssh target through its tunnel open here, e.g. `jm@localhost:2222`),
  /// then the `hosts` of the setting they lack, reached through their destination with the key of the mesh, then the
  /// machines of `aliases` they lack, reached as `<machine>.mesh` (`MeshSSHConfig`), e.g. through a tunnel open on
  /// another machine, sorted by name.
  public static func targets(
    hosts: [MeshSettings.Host], reach: [String: String], aliases: [String] = []
  ) -> [Target] {
    var targets: [String: Target] = [:]
    for machine in aliases {
      let alias = MeshSSHConfig.alias(machine)
      targets[machine] = Target(machine: machine, address: alias, arguments: [alias])
    }
    for host in hosts {
      let key = SSHHostKey(host: host.destination, options: host.options)
      targets[host.name] = Target(
        machine: host.name, address: host.destination, arguments: key.connectOptions + [host.destination])
    }
    for (machine, target) in reach {
      targets[machine] = tunnel(machine, reaching: target)
    }
    return targets.values.sorted { $0.machine < $1.machine }
  }

  /// Returns the target of `machine` through its tunnel open here, `target` as `MeshStatus.reach` gives it, e.g.
  /// `jm@localhost:2222`: to `127.0.0.1` on that port, as the tunnel listens there (`localhost` may be `::1`), its host
  /// key checked as the one trusted for `[localhost]:2222`.
  static func tunnel(_ machine: String, reaching target: String) -> Target {
    guard let colon = target.lastIndex(of: ":"), let port = Int(target[target.index(after: colon)...]) else {
      return Target(machine: machine, address: target, arguments: [target])
    }
    let destination = String(target[..<colon])
    let at = destination.lastIndex(of: "@")
    let user = at.map { String(destination[..<$0]) + "@" } ?? ""
    let host = at.map { String(destination[destination.index(after: $0)...]) } ?? destination
    let loopback = host == "localhost" ? "127.0.0.1" : host
    return Target(
      machine: machine, address: "\(user)\(loopback):\(port)",
      arguments: ["-p", String(port), "-o", "HostKeyAlias=[\(host)]:\(port)", user + loopback])
  }
}
