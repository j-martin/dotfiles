import Foundation
import NailgunFoundation

/// The pure parts of `nailgun dictation import` without a path in a mesh: the dictation database of each host of the
/// mesh, copied whole over ssh with its key, then merged here.
public enum DictationMeshImport {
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

  /// Returns the question confirming the copy of the databases of `hosts`.
  public static func question(_ hosts: [MeshSettings.Host]) -> String {
    return "Copy the dictation databases of " + hosts.map(\.name).joined(separator: ", ")
      + " over ssh and merge them here"
  }
}
