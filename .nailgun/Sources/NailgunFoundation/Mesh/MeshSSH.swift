import Foundation

/// How `mesh ssh` opens a shell on another machine of the mesh: a host of the setting through its destination with
/// the key of the mesh (`SSHHostKey`), else a machine whose tunnel opens here (`MeshStatus.reach`) through it.
public enum MeshSSH {
  /// A machine to open a shell on, and the arguments of the ssh reaching it, before any command.
  public struct Target: Equatable, Sendable {
    public var machine: String
    public var arguments: [String]

    public init(machine: String, arguments: [String]) {
      self.machine = machine
      self.arguments = arguments
    }

    /// The row of the picker showing it, e.g. `box  (box.local)`.
    public var label: String {
      return "\(machine)  (\(arguments.last ?? ""))"
    }
  }

  /// Returns the machines of `hosts` (the setting's, reached through their destination with the key of the mesh),
  /// then those of `reach` (machine to ssh target, e.g. `jm@localhost:2222`) the hosts lack, sorted by name.
  public static func targets(hosts: [MeshSettings.Host], reach: [String: String]) -> [Target] {
    var targets: [String: Target] = [:]
    for (machine, target) in reach {
      targets[machine] = Target(machine: machine, arguments: arguments(reaching: target))
    }
    for host in hosts {
      let key = SSHHostKey(host: host.destination, options: host.options)
      targets[host.name] = Target(machine: host.name, arguments: key.connectOptions + [host.destination])
    }
    return targets.values.sorted { $0.machine < $1.machine }
  }

  /// Returns the ssh arguments reaching `target`, e.g. `["-p", "2222", "jm@localhost"]` for `jm@localhost:2222`.
  static func arguments(reaching target: String) -> [String] {
    guard let colon = target.lastIndex(of: ":"), let port = Int(target[target.index(after: colon)...]) else {
      return [target]
    }
    return ["-p", String(port), String(target[..<colon])]
  }
}
