import Foundation
import NailgunFoundation

/// The pure parts of `nailgun dictation import` without a path in a mesh: the dictation database of each machine of
/// the mesh, copied whole over ssh, then merged here: the hosts of the setting with this machine's key for each, and
/// the machines that link here through the tunnels they open (`MeshStatus.reach`), e.g. on a machine whose setting
/// has no host.
public enum DictationMeshImport {
  /// A machine to copy the database of, and the ssh arguments running `remoteCommand` there.
  public struct Source: Equatable, Sendable {
    public var name: String
    public var sshArguments: [String]
  }

  /// The exit status of `remoteCommand` on a machine without a dictation database, e.g. a Linux box.
  public static let noDatabaseStatus: Int32 = 3

  /// The shell command printing a consistent copy of the machine's dictation database, made with `VACUUM INTO` so a
  /// dictation written meanwhile does not tear it, its default path assumed; exits `noDatabaseStatus` without one.
  public static let remoteCommand = """
    db="$HOME/.local/share/nailgun/dictation/dictations.sqlite"; \
    if [ ! -f "$db" ]; then exit \(noDatabaseStatus); fi; \
    dir="$(mktemp -d)" || exit 1; \
    sqlite3 "$db" "VACUUM INTO '$dir/copy.sqlite'" && cat "$dir/copy.sqlite"; \
    copied=$?; rm -rf "$dir"; exit $copied
    """

  /// Returns the ssh arguments running `remoteCommand` on `host` with this machine's key for it, asking nothing.
  public static func sshArguments(_ host: MeshSettings.Host) -> [String] {
    return SSHHostKey(host: host.destination, options: host.options).connectOptions + [
      "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", host.destination, remoteCommand,
    ]
  }

  /// Returns the ssh arguments running `remoteCommand` through a tunnel open here, `target` as `MeshStatus.reach`
  /// gives it, e.g. `jm@localhost:2222`, with the keys ssh offers; nil for a target it cannot read.
  public static func sshArguments(reach target: String) -> [String]? {
    guard let colon = target.lastIndex(of: ":"), let port = Int(target[target.index(after: colon)...]) else {
      return nil
    }
    return [
      "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-p", String(port), String(target[..<colon]),
      remoteCommand,
    ]
  }

  /// Returns the machines to copy the databases of: the `hosts` of the setting, then the machines of `reach` none of
  /// them stands for, by name.
  public static func sources(hosts: [MeshSettings.Host], reach: [String: String]) -> [Source] {
    let named = Set(hosts.flatMap { host in [host.name, shortName(host.name), shortName(host.destination)] })
    let fromHosts = hosts.map { Source(name: $0.name, sshArguments: sshArguments($0)) }
    let fromReach = reach.sorted { $0.key < $1.key }.compactMap { machine, target -> Source? in
      guard !named.contains(machine), !named.contains(shortName(machine)) else {
        return nil
      }
      return sshArguments(reach: target).map { Source(name: machine, sshArguments: $0) }
    }
    return fromHosts + fromReach
  }

  /// Returns the question confirming the copy of the databases of `sources`.
  public static func question(_ sources: [Source]) -> String {
    return "Copy the dictation databases of " + sources.map(\.name).joined(separator: ", ")
      + " over ssh and merge them here"
  }

  /// Returns a host name without its user and domain, `jm@mini.local` is `mini`.
  private static func shortName(_ host: String) -> String {
    let name = host.split(separator: "@").last.map(String.init) ?? host
    return name.split(separator: ".").first.map(String.init) ?? name
  }
}
