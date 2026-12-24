import Foundation

/// `machine <command>`: what kind of machine this is, the same in `nailgun` and `nailgun-core`.
public enum MachineCLI {
  /// Runs `arguments` (without `machine`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String) -> Int32 {
    let arguments = commandTree.expand(arguments)
    switch commandTree.dispatch(arguments, program: program) {
    case .help(let text, let status):
      print(text)
      return status
    case .unknown(let text):
      FileHandle.standardError.write(Data((text + "\n").utf8))
      return 1
    case .run:
      break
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

extension MachineCLI {
  /// The `machine` commands, their aliases, summaries and `--help`, as `space`'s.
  public static let commandTree = CommandTree(
    nodes: [
      .init(
        name: "env", aliases: ["e"], summary: "Print this machine's env, e.g. work or personal",
        detail: """
          [--write]

          Print this machine's env (e.g. work, personal) from the machineEnv setting of nailgun.yaml, its host name
          matched against the globs; --write also caches it in \(MachineEnv.cachePath), which the shell exports as
          MISE_ENV.
          """, passThrough: true)
    ])
}
