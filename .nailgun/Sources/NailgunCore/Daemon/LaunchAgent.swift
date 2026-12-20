import Foundation

/// The `dev.nailgun` LaunchAgent keeping the daemon running: it restarts it whenever it exits, so quitting unloads it
/// instead, until `nailgun daemon start` or the next login.
public enum LaunchAgent {
  /// Label of the LaunchAgent, installed by `scripts/nailgun-agent`.
  public static let label = "dev.nailgun"

  /// Returns the path of its plist in the `home` directory.
  public static func plistPath(home: String) -> String {
    return "\(home)/Library/LaunchAgents/\(label).plist"
  }

  /// Returns the `launchctl` arguments unloading it for the user `uid`, which stops the daemon.
  public static func quitArguments(uid: UInt32) -> [String] {
    return ["bootout", "gui/\(uid)/\(label)"]
  }

  /// Returns the `launchctl` arguments loading it from `plist` for the user `uid`, which starts the daemon.
  public static func startArguments(uid: UInt32, plist: String) -> [String] {
    return ["bootstrap", "gui/\(uid)", plist]
  }
}
