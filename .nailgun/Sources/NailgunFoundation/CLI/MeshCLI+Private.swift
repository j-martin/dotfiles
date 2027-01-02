import Foundation

/// `mesh private`: shares `~/.config/private` with the machines of the mesh of the same kind (`machineEnv`).
extension MeshCLI {
  /// The directory shared, as each machine names it.
  static let privateDirectory = "~/.config/private"
  /// The rsync patterns of the files each machine keeps to itself, one a line, in the shared directory.
  static let privateIgnoreFile = ".mesh-sync-ignore"

  /// Syncs `~/.config/private` with the machines of `arguments` (every machine of the mesh without any) whose
  /// `machineEnv` is this machine's, both ways, the newer copy of each file winning (`rsync --update`); nothing is
  /// deleted. A file marking parts with `PrivateFileMerge`'s comments keeps them on each machine. `--dry-run` tells what
  /// would change.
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
        let marked = localMarkedFiles(local).union(try remoteMarkedFiles(alias)).sorted()
        for pull in [true, false] {
          let argv = privateRsyncArguments(
            alias: alias, local: local, pull: pull, dryRun: dryRun,
            ignore: FileManager.default.fileExists(atPath: local + "/" + privateIgnoreFile), marked: marked)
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
        for file in marked {
          if let line = try mergeMarked(file, alias: alias, machine: machine, local: local, dryRun: dryRun) {
            print(line)
          }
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
  static func privateRsyncArguments(
    alias: String, local: String, pull: Bool, dryRun: Bool, ignore: Bool, marked: [String] = []
  ) -> [String] {
    var arguments = [
      "--archive", "--update", "--itemize-changes", "--rsh", "ssh -o BatchMode=yes", "--exclude", ".DS_Store",
    ]
    if ignore {
      arguments += ["--exclude-from", local + "/" + privateIgnoreFile]
    }
    for file in marked {
      arguments += ["--exclude", "/" + file]
    }
    if dryRun {
      arguments.append("--dry-run")
    }
    let remote = "\(alias):\(privateDirectory)/"
    return arguments + (pull ? [remote, local + "/"] : [local + "/", remote])
  }

  /// The files of `local` marking parts to keep to each machine (`PrivateFileMerge`), relative to it.
  static func localMarkedFiles(_ local: String) -> Set<String> {
    let files = FileManager.default.enumerator(atPath: local)?.compactMap { $0 as? String } ?? []
    return Set(
      files.filter { file in
        guard let text = try? String(contentsOfFile: local + "/" + file, encoding: .utf8) else {
          return false
        }
        return PrivateFileMerge.hasMarkers(text)
      })
  }

  /// The files of the shared directory on the machine at `alias` marking parts to keep to each machine.
  private static func remoteMarkedFiles(_ alias: String) throws -> Set<String> {
    let pattern = "\(PrivateFileMerge.skipNext)|\(PrivateFileMerge.skipBegin)"
    let result = try Shell.capture(
      "ssh",
      ["-o", "BatchMode=yes", alias, "cd \(privateDirectory) && grep -rlE \(Shell.quote(pattern)) . || true"],
      timeout: 30)
    guard result.status == 0 else {
      throw MeshFailure(description: String(decoding: result.errors, as: UTF8.self))
    }
    return Set(
      String(decoding: result.output, as: UTF8.self).split(separator: "\n").map {
        $0.hasPrefix("./") ? String($0.dropFirst(2)) : String($0)
      })
  }

  /// Copies the newer copy of the marked `file` over the other, keeping the other's parts kept to each machine
  /// (`PrivateFileMerge.merge`) and taking the newer one's modification time, so it is not sent back. Returns what it
  /// did, nil when nothing.
  private static func mergeMarked(_ file: String, alias: String, machine: String, local: String, dryRun: Bool)
    throws -> String?
  {
    let files = FileManager.default
    let temporary = NSTemporaryDirectory() + "nailgun-private-\(UUID().uuidString)"
    defer { try? files.removeItem(atPath: temporary) }
    let remote = "\(alias):\(privateDirectory)/\(file)"
    let fetched = try Shell.capture(
      "rsync", ["--times", "--rsh", "ssh -o BatchMode=yes", remote, temporary], timeout: 60)
    let localPath = local + "/" + file
    let date = { (path: String) in (try? files.attributesOfItem(atPath: path))?[.modificationDate] as? Date }
    let theirs = fetched.status == 0 ? date(temporary) : nil
    let mine = date(localPath)
    guard theirs != mine, let newer = [mine, theirs].compactMap({ $0 }).max() else {
      return nil
    }
    let pull = theirs == newer
    let source = try String(contentsOfFile: pull ? temporary : localPath, encoding: .utf8)
    let destination = (try? String(contentsOfFile: pull ? localPath : temporary, encoding: .utf8)) ?? ""
    let merged =
      (pull ? mine : theirs) == nil ? source : PrivateFileMerge.merge(source: source, destination: destination)
    let direction = pull ? "from \(machine)" : "to \(machine)"
    if dryRun {
      return "\(direction) (dry run): \(file), its parts kept to each machine left alone"
    }
    let written = pull ? localPath : temporary
    try files.createDirectory(
      atPath: (written as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try merged.write(toFile: written, atomically: true, encoding: .utf8)
    try files.setAttributes([.modificationDate: newer], ofItemAtPath: written)
    if !pull {
      let sent = try Shell.capture(
        "rsync", ["--times", "--rsh", "ssh -o BatchMode=yes", temporary, remote], timeout: 60)
      guard sent.status == 0 else {
        throw MeshFailure(description: String(decoding: sent.errors, as: UTF8.self))
      }
    }
    return "\(direction): \(file), its parts kept to each machine left alone"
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
