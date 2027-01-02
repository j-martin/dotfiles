import Foundation

/// `mesh private`: shares `~/.config/private` with the machines of the mesh of the same kind (`machineEnv`).
extension MeshCLI {
  /// The directory shared, as each machine names it.
  static let privateDirectory = "~/.config/private"
  /// The rsync patterns of the files each machine keeps to itself, one a line, in the shared directory.
  static let privateIgnoreFile = ".mesh-sync-ignore"

  /// Syncs `~/.config/private` with the machines of `arguments` (every machine of the mesh without any) whose
  /// `machineEnv` is this machine's, both ways, the newer copy of each file winning (`rsync --update`); nothing is
  /// deleted. `--dry-run` tells what would change.
  static func syncPrivate(_ arguments: [String]) throws -> Int32 {
    let dryRun = arguments.contains("--dry-run")
    let named = arguments.filter { !$0.hasPrefix("-") }
    let config = (try? String(contentsOfFile: MeshSSHConfig.path, encoding: .utf8)) ?? ""
    let here = MeshSettings.defaultName()
    let known = MeshSSHConfig.machines(in: config).filter { $0 != here }
    let unknown = named.filter { !known.contains($0) }
    guard unknown.isEmpty else {
      return fail(
        "Not a machine of the mesh: \(unknown.joined(separator: ", ")); machines: \(known.joined(separator: ", "))")
    }
    let env = MachineEnv.resolved()
    let local = Paths.expand(privateDirectory)
    var failed = false
    for machine in named.isEmpty ? known : named {
      let alias = MeshSSHConfig.alias(machine)
      let theirs = Spinner.loading("the kind of \(machine)") { remoteEnv(alias) }
      guard theirs == env else {
        SpaceCLI.printError("⚠️ \(machine): skipped, a \(theirs ?? "unknown") machine, this one \(env)")
        continue
      }
      do {
        _ = try Shell.run(
          "ssh", ["-o", "BatchMode=yes", alias, "mkdir -p \(privateDirectory) && chmod 700 \(privateDirectory)"])
        for pull in [true, false] {
          let argv = privateRsyncArguments(
            alias: alias, local: local, pull: pull, dryRun: dryRun,
            ignore: FileManager.default.fileExists(atPath: local + "/" + privateIgnoreFile))
          let result = try Shell.capture("rsync", argv, timeout: 300)
          guard result.status == 0 else {
            throw MeshFailure(description: String(decoding: result.errors, as: UTF8.self))
          }
          let changes = String(decoding: result.output, as: UTF8.self).split(separator: "\n").filter {
            !$0.hasPrefix(".d")
          }
          let direction = pull ? "from \(machine)" : "to \(machine)"
          print(
            changes.isEmpty
              ? "\(direction): nothing newer"
              : "\(direction)\(dryRun ? " (dry run)" : ""):\n" + changes.map { "  \($0)" }.joined(separator: "\n"))
        }
      } catch {
        failed = true
        SpaceCLI.printError("⚠️ \(machine): \(error)")
      }
    }
    return failed ? 1 : 0
  }

  /// The rsync arguments copying the files of `~/.config/private` newer on one side to the other: from the machine
  /// at `alias` to `local` when `pull`, else the other way; listing each change, the files of `privateIgnoreFile`
  /// left out when `ignore`.
  static func privateRsyncArguments(alias: String, local: String, pull: Bool, dryRun: Bool, ignore: Bool) -> [String] {
    var arguments = [
      "--archive", "--update", "--itemize-changes", "--rsh", "ssh -o BatchMode=yes", "--exclude", ".DS_Store",
    ]
    if ignore {
      arguments += ["--exclude-from", local + "/" + privateIgnoreFile]
    }
    if dryRun {
      arguments.append("--dry-run")
    }
    let remote = "\(alias):\(privateDirectory)/"
    return arguments + (pull ? [remote, local + "/"] : [local + "/", remote])
  }

  /// The `machineEnv` of the machine at `alias`, nil when it cannot tell.
  private static func remoteEnv(_ alias: String) -> String? {
    let command =
      "~/bin/nailgun-core utils machine env 2>/dev/null || ~/bin/nailgun utils machine env 2>/dev/null"
      + " || cat ~/.local/share/machine/env"
    guard
      let result = try? Shell.capture(
        "ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10", alias, command], timeout: 30),
      result.status == 0
    else {
      return nil
    }
    let env = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return env.isEmpty ? nil : env
  }
}
