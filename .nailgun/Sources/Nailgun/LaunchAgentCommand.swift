import Foundation
import NailgunCore
import NailgunKit

/// `nailgun daemon quit` and `nailgun daemon start`: unload and load the LaunchAgent running the daemon, which would restart it if
/// it only exited.
enum LaunchAgentCommand {
  /// Runs `quit` or `start`, the first of `arguments`.
  static func run(_ arguments: [String]) {
    guard arguments.count == 1 else {
      fail("Usage: nailgun daemon quit|start")
    }
    let uid = getuid()
    let plist = LaunchAgent.plistPath(home: FileManager.default.homeDirectoryForCurrentUser.path)
    let launchctl: [String]
    if arguments[0] == "quit" {
      launchctl = LaunchAgent.quitArguments(uid: uid)
    } else {
      guard FileManager.default.fileExists(atPath: plist) else {
        fail("No LaunchAgent at \(plist), install it with `mise run agent` in ~/.nailgun")
      }
      launchctl = LaunchAgent.startArguments(uid: uid, plist: plist)
    }
    do {
      try Shell.run("launchctl", launchctl)
    } catch {
      fail("Could not \(arguments[0]) the daemon: \(error)")
    }
    if arguments[0] == "quit" {
      // `open` started the app, so it outlives its LaunchAgent.
      _ = try? Shell.run(
        "pkill", ["-a", "-f", LaunchAgent.daemonCommand(home: FileManager.default.homeDirectoryForCurrentUser.path)])
    }
  }
}
