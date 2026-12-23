import Foundation

/// The sync of the dotfiles (`nailgun daemon sync`, `h sync`, the mesh's pull): `git sync` of the bare repository with
/// the home directory as work tree, then what the pull calls for: nailgun rebuilt in the background when its sources
/// changed (`nailgun-core` and its `nailgun-core-mesh` service on Linux), else its config reloaded, the Spacemacs lock checked
/// against this machine when it changed, and the tools and packages of the global mise config installed.
public enum HomeSync {
  private static var home: String { Paths.expand("~") }

  /// Returns the sync of the dotfiles with `options`, talking to `console`.
  public static func sync(options: GitSync.Options, console: GitConsole) -> GitSync {
    var sync = GitSync(options: options, console: console, directory: home, environment: GitSync.homeEnvironment)
    let pulled = sync
    sync.afterPull = { before, after in
      try afterPull(
        changed: pulled.changedPaths(from: before, to: after), defersRebuild: options.defersRebuild, console: console)
    }
    return sync
  }

  /// Does what the pull of the paths `changed` calls for, the rebuild left pending when `defersRebuild`; a rebuild
  /// pending from an earlier sync starts with this one's.
  static func afterPull(changed: [String], defersRebuild: Bool, console: GitConsole) throws {
    let actions = Self.actions(changed: changed, linux: isLinux)
    if actions.contains(.installMiseTools), Shell.has("mise") {
      installMiseTools(console: console)
    }
    if actions.contains(.rebuildNailgun) || actions.contains(.rebuildNailgunCore) {
      if defersRebuild {
        try setRebuildPending(true)
        console.print("The sync pulled nailgun changes: rebuilding it once the mesh sync is done")
      } else {
        try setRebuildPending(false)
        if let rebuild = try startRebuild() {
          console.print("The sync pulled nailgun changes: rebuilding it in the background (\(rebuild.log))")
        }
      }
    } else if !defersRebuild {
      try rebuildPending(print: console.print)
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
  }

  /// Starts the rebuild a mesh sync left pending, if any, in the background; returns whether it started one.
  @discardableResult
  public static func rebuildPending(print: (String) -> Void, storePath: String = NailgunStore.defaultPath) throws
    -> Bool
  {
    guard let rebuild = try startPendingRebuild(storePath: storePath) else {
      return false
    }
    print("Rebuilding nailgun in the background (\(rebuild.log))")
    return true
  }

  /// A rebuild running in the background, writing to its log.
  public struct Rebuild {
    public let process: Process
    public let log: String

    /// Calls `output` with what the rebuild writes to its log until it exits, and returns its exit status. It does
    /// not return when the rebuild ends the process following it, e.g. by restarting the daemon running it.
    public func follow(_ output: (String) -> Void) -> Int32 {
      let file = FileHandle(forReadingAtPath: log)
      defer { try? file?.close() }
      var running = true
      while running {
        running = process.isRunning
        if let data = try? file?.readToEnd(), !data.isEmpty {
          output(String(decoding: data, as: UTF8.self))
        }
        if running {
          Thread.sleep(forTimeInterval: 0.5)
        }
      }
      return process.terminationStatus
    }
  }

  /// Starts the rebuild a mesh sync left pending, nil when none is.
  public static func startPendingRebuild(storePath: String = NailgunStore.defaultPath) throws -> Rebuild? {
    let store = try NailgunStore(path: storePath)
    guard store.read(rebuildDocument, as: Bool.self) == true else {
      return nil
    }
    try store.write(rebuildDocument, false)
    return try startRebuild()
  }

  /// Whether a mesh sync left a rebuild pending, without starting it.
  public static func isRebuildPending(storePath: String = NailgunStore.defaultPath) -> Bool {
    return (try? NailgunStore(path: storePath))?.read(rebuildDocument, as: Bool.self) == true
  }

  /// The nailgun store document telling whether a rebuild waits for a mesh sync to end.
  static let rebuildDocument = "home-rebuild-pending"

  static func setRebuildPending(_ pending: Bool, storePath: String = NailgunStore.defaultPath) throws {
    try NailgunStore(path: storePath).write(rebuildDocument, pending)
  }

  /// Rebuilds nailgun in the background, restarting its daemon (`nailgun-core` and its `nailgun-core-mesh` service on Linux);
  /// nil when it is not installed.
  private static func startRebuild() throws -> Rebuild? {
    if isLinux {
      guard Shell.has("nailgun-core") else {
        return nil
      }
      let log = Paths.expand("~/.local/state/nailgun-core/rebuild.log")
      let script =
        "cd \"$HOME/.nailgun\" && mise run nailgun-core:install && "
        + "if systemctl --user --quiet is-active nailgun-core-mesh; then systemctl --user restart nailgun-core-mesh; fi"
      return Rebuild(process: try detach("sh", ["-c", script], log: log), log: log)
    }
    guard Shell.has("nailgun") else {
      return nil
    }
    let log = Paths.expand("~/Library/Logs/nailgun/reload.log")
    return Rebuild(process: try detach("nailgun", ["daemon", "rebuild"], log: log), log: log)
  }

  /// Installs the tools and the bootstrap packages of the global mise config missing here, e.g. a version another
  /// machine upgraded in the lockfile or a tool just added, running `mise install` in the home directory. Its
  /// `MISE_ENV` is this machine's, which a daemon started without the shell's environment lacks. A failure is a
  /// warning: the pull is done.
  private static func installMiseTools(console: GitConsole) {
    let status = try? console.run(
      "mise", ["install"], in: home, environment: ["MISE_ENV": MachineEnv.resolved()])
    if status != 0 {
      console.printError("⚠️ `mise install` failed in \(home): the tools of the global mise config may be missing")
    }
  }

  /// What a pull calls for.
  enum Action: Equatable {
    case rebuildNailgun, rebuildNailgunCore, reloadConfig, checkSpacemacsLock, installMiseTools
  }

  /// Returns what the pull of the paths `changed` calls for, on Linux when `linux`: the mise tools first, as a rebuild
  /// may need a version the pull brought.
  static func actions(changed: [String], linux: Bool) -> [Action] {
    var actions: [Action] = [.installMiseTools]
    if changed.contains(where: { $0.hasPrefix(".nailgun/") }) {
      actions.append(linux ? .rebuildNailgunCore : .rebuildNailgun)
    } else if !linux {
      actions.append(.reloadConfig)
    }
    if changed.contains(".spacemacs.d/spacemacs.lock") {
      actions.append(.checkSpacemacsLock)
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
  static func detach(_ program: String, _ arguments: [String], log: String) throws -> Process {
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
    return process
  }
}
