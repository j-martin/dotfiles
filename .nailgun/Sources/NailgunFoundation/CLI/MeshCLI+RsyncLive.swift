import Foundation

/// `mesh rsync-live`: edit here, run on another machine of the mesh. Syncs the repository (or directory) holding the
/// current directory to the machine, its changes put in place together, runs a command there, then syncs again and
/// restarts the command on each change, until interrupted.
extension MeshCLI {
  /// Where the copies go on a machine, a directory per repository.
  static let rsyncLiveRoot = "~/src/mesh-rsync-live"

  /// What `mesh rsync-live` was asked.
  struct RsyncLiveRequest: Equatable {
    var machine: String
    var command: [String]
    var dryRun = false
    var directory: String?

    /// Returns the request of `arguments`, `[--dry-run] [--directory <path>] <machine> [--] <command...>`,
    /// nil when the machine or the command is missing.
    static func parse(_ arguments: [String]) -> RsyncLiveRequest? {
      var request = RsyncLiveRequest(machine: "", command: [])
      var index = 0
      while index < arguments.count, arguments[index].hasPrefix("-"), arguments[index] != "--" {
        switch arguments[index] {
        case "--dry-run", "-n":
          request.dryRun = true
        case "--directory", "-d":
          index += 1
          guard index < arguments.count else {
            return nil
          }
          request.directory = arguments[index]
        default:
          return nil
        }
        index += 1
      }
      guard index < arguments.count else {
        return nil
      }
      request.machine = arguments[index]
      var rest = Array(arguments[(index + 1)...])
      if rest.first == "--" {
        rest.removeFirst()
      }
      request.command = rest
      return request.command.isEmpty ? nil : request
    }
  }

  /// Runs `mesh rsync-live`, see `RsyncLiveRequest.parse`.
  static func rsyncLive(_ arguments: [String]) throws -> Int32 {
    guard let request = RsyncLiveRequest.parse(arguments) else {
      return fail("Usage: rsync-live [--dry-run] [--directory <path>] <machine> [--] <command...>")
    }
    let config = (try? String(contentsOfFile: MeshSSHConfig.path, encoding: .utf8)) ?? ""
    let machines = MeshSSHConfig.machines(in: config)
    guard machines.contains(request.machine) else {
      return fail("Not a machine of the mesh: \(request.machine); machines: \(machines.joined(separator: ", "))")
    }
    let cwd = FileManager.default.currentDirectoryPath
    let local =
      (try? Shell.capture("git", ["rev-parse", "--show-toplevel"], in: cwd)).flatMap { result in
        result.status == 0
          ? String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
      } ?? cwd
    let remote = request.directory ?? rsyncLiveRoot + "/" + (local as NSString).lastPathComponent
    let relative = cwd == local ? "" : String(cwd.dropFirst(local.count + 1))
    let alias = MeshSSHConfig.alias(request.machine)
    let remoteCommand = rsyncLiveCommand(request.command, in: remote, relative: relative)
    guard try rsyncLiveSync(local: local, alias: alias, remote: remote, dryRun: request.dryRun) else {
      return 1
    }
    guard !request.dryRun else {
      print("Would run on \(request.machine): \(remoteCommand)")
      return 0
    }
    // A remote terminal hangs the command up once ssh ends, so a restart never leaves the previous one running.
    let sshArguments = ["-tt", alias, remoteCommand]
    return try watch(local: local, alias: alias, remote: remote, machine: request.machine, ssh: sshArguments)
  }

  /// The command run in the copy `remote` on the machine: `command` in its directory `relative`, through a login
  /// shell so its tools are on its path.
  static func rsyncLiveCommand(_ command: [String], in remote: String, relative: String) -> String {
    let directory = relative.isEmpty ? remote : remote + "/" + relative
    let line = command.count == 1 ? command[0] : command.map(wordQuoted).joined(separator: " ")
    return "cd \(tildeQuoted(directory)) && exec \"${SHELL:-/bin/sh}\" -l -c \(Shell.quote(line))"
  }

  /// `word` as is when the shell reads it so, e.g. `test` or `--filter=a`, else quoted.
  private static func wordQuoted(_ word: String) -> String {
    let plain =
      !word.isEmpty
      && word.unicodeScalars.allSatisfy {
        CharacterSet.alphanumerics.contains($0) || "-_./=:,+@%".unicodeScalars.contains($0)
      }
    return plain ? word : Shell.quote(word)
  }

  /// `path` quoted for a remote shell, a leading `~/` left for it to expand.
  private static func tildeQuoted(_ path: String) -> String {
    guard path.hasPrefix("~/") else {
      return Shell.quote(path)
    }
    return "~/" + Shell.quote(String(path.dropFirst(2)))
  }

  /// The rsync arguments copying `local` to `remote` on the machine `alias`: its files git does not ignore, `.git`
  /// left out, the files gone here deleted there, every change put in place together once all arrived.
  static func rsyncLiveArguments(local: String, alias: String, remote: String, dryRun: Bool) -> [String] {
    var arguments = [
      "--archive", "--compress", "--delete", "--delay-updates", "--itemize-changes",
      "--filter", ":- .gitignore", "--exclude", "/.git",
      "--rsh", "ssh -o BatchMode=yes",
    ]
    if dryRun {
      arguments.append("--dry-run")
    }
    return arguments + [local + "/", alias + ":" + remote + "/"]
  }

  /// Syncs `local` to `remote`, printing what changed; returns whether it worked.
  private static func rsyncLiveSync(local: String, alias: String, remote: String, dryRun: Bool) throws -> Bool {
    _ = try Shell.capture("ssh", ["-o", "BatchMode=yes", alias, "mkdir -p \(tildeQuoted(remote))"], timeout: 30)
    let rsync =
      FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/rsync") ? "/opt/homebrew/bin/rsync" : "rsync"
    let result = try Shell.capture(
      rsync, rsyncLiveArguments(local: local, alias: alias, remote: remote, dryRun: dryRun), timeout: 600)
    guard result.status == 0 else {
      SpaceCLI.printError("⚠️ rsync failed: " + String(decoding: result.errors, as: UTF8.self))
      return false
    }
    let changes = String(decoding: result.output, as: UTF8.self).split(separator: "\n").filter {
      !$0.hasPrefix(".d")
    }
    if !changes.isEmpty {
      SpaceCLI.printError("Synced \(changes.count) change\(changes.count == 1 ? "" : "s") to \(alias):\(remote)")
    }
    return true
  }

  /// Runs the command, then, on each change of `local` (told by FSEvents on macOS, polled elsewhere, then checked
  /// against the files git keeps, so a build's output restarts nothing), syncs it again and restarts the command, until interrupted.
  private static func watch(local: String, alias: String, remote: String, machine: String, ssh: [String]) throws
    -> Int32
  {
    var process = try startRsyncLive(ssh)
    var snapshot = rsyncLiveSnapshot(local)
    var reported = false
    let changed = DispatchSemaphore(value: 0)
    #if canImport(CoreServices)
      let watcher = FileWatcher(paths: [local], latency: 0.2, queue: DispatchQueue(label: "rsync-live")) { _ in
        changed.signal()
      }
      defer { watcher.stop() }
    #endif
    while true {
      // FSEvents wakes it at once on macOS; the wait's end checks the command, and polls on Linux.
      _ = changed.wait(timeout: .now() + 0.5)
      if !process.isRunning, !reported {
        SpaceCLI.printError("Exited \(process.terminationStatus) on \(machine), waiting for changes (⌃C to stop)")
        reported = true
      }
      let next = rsyncLiveSnapshot(local)
      guard next != snapshot else {
        continue
      }
      Thread.sleep(forTimeInterval: 0.3)
      snapshot = rsyncLiveSnapshot(local)
      guard try rsyncLiveSync(local: local, alias: alias, remote: remote, dryRun: false) else {
        continue
      }
      if process.isRunning {
        process.terminate()
        process.waitUntilExit()
      }
      SpaceCLI.printError("Restarting on \(machine)")
      process = try startRsyncLive(ssh)
      reported = false
    }
  }

  private static func startRsyncLive(_ ssh: [String]) throws -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["ssh"] + ssh
    try process.run()
    return process
  }

  /// The modification time and size of each file of `local` git does not ignore (every file outside a repository).
  static func rsyncLiveSnapshot(_ local: String) -> [String: String] {
    let listed = try? Shell.capture("git", ["ls-files", "-z", "--cached", "--others", "--exclude-standard"], in: local)
    let files: [String]
    if let listed, listed.status == 0 {
      files = listed.output.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
    } else {
      files = (FileManager.default.enumerator(atPath: local)?.compactMap { $0 as? String } ?? []).filter {
        !$0.hasPrefix(".git/")
      }
    }
    var snapshot: [String: String] = [:]
    for file in files {
      let attributes = try? FileManager.default.attributesOfItem(atPath: local + "/" + file)
      let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
      snapshot[file] = "\(date) \(attributes?[.size] as? Int ?? -1)"
    }
    return snapshot
  }
}
