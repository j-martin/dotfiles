import Foundation

/// The sync of the dotfiles (`nailgun daemon sync`, `h sync`, the mesh's pull): `git sync` of the bare repository with
/// the home directory as work tree, then what the pull calls for: nailgun rebuilt in the background when its sources
/// changed (`stapler` and its `stapler-mesh` service on Linux), else its config reloaded, and the Spacemacs lock
/// checked against this machine when it changed, as the global mise lockfile is: a warning for the tools it locks that
/// this machine has not installed.
public enum HomeSync {
  private static var home: String { Paths.expand("~") }

  /// Returns the sync of the dotfiles with `options`, talking to `console`.
  public static func sync(options: GitSync.Options, console: GitConsole) -> GitSync {
    var sync = GitSync(options: options, console: console, directory: home, environment: GitSync.homeEnvironment)
    let pulled = sync
    sync.afterPull = { before, after in
      try afterPull(changed: pulled.changedPaths(from: before, to: after), console: console)
    }
    return sync
  }

  /// Does what the pull of the paths `changed` calls for.
  static func afterPull(changed: [String], console: GitConsole) throws {
    let actions = Self.actions(changed: changed, linux: isLinux)
    if actions.contains(.rebuildNailgun), Shell.has("nailgun") {
      let log = Paths.expand("~/Library/Logs/nailgun/reload.log")
      console.print("The sync pulled nailgun changes: rebuilding it in the background (\(log))")
      try detach("nailgun", ["daemon", "reload"], log: log)
    }
    if actions.contains(.rebuildStapler), Shell.has("stapler") {
      let log = Paths.expand("~/.local/state/stapler/rebuild.log")
      console.print("The sync pulled nailgun changes: rebuilding stapler in the background (\(log))")
      let script =
        "cd \"$HOME/.nailgun\" && mise run stapler:install && "
        + "if systemctl --user --quiet is-active stapler-mesh; then systemctl --user restart stapler-mesh; fi"
      try detach("sh", ["-c", script], log: log)
    }
    if actions.contains(.reloadConfig), Shell.has("nailgun") {
      console.print("Reloading the nailgun config")
      _ = try? Shell.capture("nailgun", ["daemon", "send", "reload"])
    }
    if actions.contains(.checkSpacemacsLock), FileManager.default.fileExists(atPath: home + "/.emacs.d"),
      Shell.has("spacemacs-lock")
    {
      console.print("The sync pulled a new Spacemacs lock:")
      _ = try? console.run("spacemacs-lock", ["check"], in: home, environment: [:])
    }
    if actions.contains(.checkMiseLock), Shell.has("mise") {
      warnAboutMissingMiseTools(console: console)
    }
  }

  /// Warns about the tools of the global mise config whose locked version this machine has not installed, e.g. one
  /// another machine upgraded, so they differ between machines until `mise install`. Its `MISE_ENV` is this
  /// machine's, which a daemon started without the shell's environment lacks, so the env's own tools are checked too.
  private static func warnAboutMissingMiseTools(console: GitConsole) {
    guard
      let captured = try? Shell.capture(
        "mise", ["ls", "--global", "--missing"], in: home, environment: ["MISE_ENV": MachineEnv.resolved()]),
      captured.status == 0
    else {
      console.printError("⚠️ The sync pulled a new mise lockfile, but `mise ls --global --missing` failed")
      return
    }
    let missing = String(decoding: captured.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    if missing.isEmpty {
      return
    }
    console.printError(
      "⚠️ The sync pulled a mise lockfile with versions this machine does not have (`mise install` installs them):")
    console.printError(missing)
  }

  /// What a pull calls for.
  enum Action: Equatable {
    case rebuildNailgun, rebuildStapler, reloadConfig, checkSpacemacsLock, checkMiseLock
  }

  /// Returns what the pull of the paths `changed` calls for, on Linux when `linux`.
  static func actions(changed: [String], linux: Bool) -> [Action] {
    var actions: [Action] = []
    if changed.contains(where: { $0.hasPrefix(".nailgun/") }) {
      actions.append(linux ? .rebuildStapler : .rebuildNailgun)
    } else if !linux {
      actions.append(.reloadConfig)
    }
    if changed.contains(".spacemacs.d/spacemacs.lock") {
      actions.append(.checkSpacemacsLock)
    }
    if changed.contains(".config/mise/mise.lock") {
      actions.append(.checkMiseLock)
    }
    return actions
  }

  private static var isLinux: Bool {
    #if os(Linux)
      return true
    #else
      return false
    #endif
  }

  /// Starts `program` in the background, its output in `log`, ignoring the hangup of the terminal it was started from,
  /// so it outlives this process, e.g. a rebuild restarting the daemon that pulled.
  private static func detach(_ program: String, _ arguments: [String], log: String) throws {
    guard let nohup = Shell.which("nohup"), let path = Shell.which(program) else {
      throw GitFailure("\(program) not found to run in the background")
    }
    try FileManager.default.createDirectory(
      atPath: (log as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: log, contents: nil)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: nohup)
    process.arguments = [path] + arguments
    process.currentDirectoryURL = URL(fileURLWithPath: home)
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = Shell.paths.joined(separator: ":")
    environment["GIT_DIR"] = nil
    environment["GIT_WORK_TREE"] = nil
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    let output = FileHandle(forWritingAtPath: log)
    process.standardOutput = output
    process.standardError = output
    try process.run()
  }
}
