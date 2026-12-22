import Foundation

/// `machine <command>`: what kind of machine this is, the same in `nailgun` and `nailgun-core`.
public enum MachineCLI {
  /// Runs `arguments` (without `machine`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String) -> Int32 {
    let usage = """
      Usage: \(program) <command> [options]

      Commands:
        env [--write]    Print this machine's env (e.g. work, personal) from the machineEnv setting of nailgun.yaml,
                         its host name matched against the globs; --write also caches it in
                         \(MachineEnv.cachePath), which the shell exports as MISE_ENV (alias e)
        help             Show this help
      """
    let commands = ["e": "env"]
    let command = arguments.first.map { commands[$0] ?? $0 }
    if command == nil || command == "help" || arguments.contains("--help") || arguments.contains("-h") {
      print(usage)
      return command == nil ? 1 : 0
    }
    guard command == "env" else {
      FileHandle.standardError.write(Data("No command \(arguments[0])\n\n\(usage)\n".utf8))
      return 1
    }
    let options = Set(arguments.dropFirst())
    guard options.isSubset(of: ["--write"]) else {
      FileHandle.standardError.write(Data("Unknown option \(options.subtracting(["--write"]).sorted()[0])\n".utf8))
      return 1
    }
    do {
      let env = try MachineEnv.current()
      if options.contains("--write") {
        try MachineEnv.write(env)
      }
      print(env)
      return 0
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      return 1
    }
  }
}
