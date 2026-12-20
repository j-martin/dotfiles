import Foundation

/// `ssh <command>`: this machine's keys for its hosts and the reverse tunnels of `sshr`, the same in `nailgun` and
/// `stapler`.
public enum SSHCLI {
  /// Runs `arguments` (without `ssh`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String, prompter: Prompter = TerminalPrompter()) -> Int32 {
    let usage = """
      Usage: \(program) <command> [options]

      Commands:
        key <host> [ssh options...]              Make this machine's key for the host, ~/.ssh/host-<host>, copy it
                                                 there once (its password asked), and check it is accepted (alias k)
        reverse <host> [port] [ssh options...]   Open a reverse tunnel to the host in the background (sshr), port
                                                 \(SSHReverse.defaultPort) by default, so `\(program) back` there opens a shell
                                                 back here; both stay awake while it is open (alias r)
        back                                     On the host of a tunnel, open a shell back on the machine it came
                                                 from (alias b)
        help                                     Show this help
      """
    let commands = ["k": "key", "r": "reverse", "b": "back"]
    let command = arguments.first.map { commands[$0] ?? $0 }
    if command == nil || command == "help" || arguments.contains("--help") || arguments.contains("-h") {
      print(usage)
      return command == nil ? 1 : 0
    }
    let rest = Array(arguments.dropFirst())
    do {
      switch command {
      case "key":
        guard let host = rest.first else {
          return fail("Usage: \(program) key <host> [ssh options...]")
        }
        let key = SSHHostKey(host: host, options: Array(rest.dropFirst()))
        try key.ensure(prompter: prompter)
        print(key.path)
        return 0
      case "reverse":
        guard let host = rest.first else {
          return fail("Usage: \(program) reverse <host> [port] [ssh options...]")
        }
        var options = Array(rest.dropFirst())
        var port = SSHReverse.defaultPort
        if let first = options.first, let number = Int(first) {
          port = number
          options.removeFirst()
        }
        try SSHReverse(host: host, port: port, options: options).open(prompter: prompter)
        return 0
      case "back":
        return try SSHReverse.back()
      default:
        return fail("No command \(arguments[0])\n\n\(usage)")
      }
    } catch {
      return fail("\(error)")
    }
  }

  private static func fail(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return 1
  }
}
