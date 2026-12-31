import Foundation

/// `ssh <command>`: this machine's keys for its hosts and the reverse tunnels of `sshr`, the same in `nailgun` and
/// `nailgun-core`.
public enum SSHCLI {
  /// Runs `arguments` (without `ssh`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String, prompter: Prompter = TerminalPrompter()) -> Int32 {
    let arguments = commandTree.expand(arguments)
    switch commandTree.dispatch(arguments, program: program) {
    case .help(let text, let status):
      print(text)
      return status
    case .unknown(let text):
      return fail(text)
    case .run:
      break
    }
    let command = arguments.first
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
        let reverse: SSHReverse
        let meshHosts: [MeshSettings.Host]
        do {
          meshHosts = try MeshSettings.load()?.hosts ?? []
          reverse = try SSHReverse.parse(rest, meshHosts: meshHosts)
        } catch {
          return fail("\(error)\nUsage: \(program) reverse <host> [--port <n>] [ssh options...]")
        }
        // Opening it again would find the port taken there and kill its holder: the mesh link.
        if let status = try? MeshCLI.status(), let tunnel = reverse.carried(by: status, meshHosts: meshHosts) {
          print("✓ \(tunnel.line)")
          return 0
        }
        try reverse.open(prompter: prompter)
        return 0
      case "back":
        return try SSHReverse.back()
      case "rotate":
        try SSHRotate().run(rest) { try prompter.confirm($0, default: true) }
        return 0
      default:
        return 1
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

extension SSHCLI {
  /// The `ssh` commands, their aliases, summaries and `--help`, as `space`'s.
  public static let commandTree = CommandTree(
    nodes: [
      .init(
        name: "key", aliases: ["k"], summary: "Make this machine's key for a host and have the host accept it",
        detail: """
          <host> [ssh options...]

          Make this machine's key for the host, ~/.ssh/host-<host>, copy it there once (its password asked), and
          check it is accepted.
          """, passThrough: true),
      .init(
        name: "reverse", aliases: ["r"], summary: "Open a reverse tunnel to a host in the background (sshr)",
        detail: """
          <host> [--port <n>] [ssh options...]

          Open a reverse tunnel to the host in the background (sshr), on port <n> there (a bare number after the host
          too), else the `reversePort` of the mesh host of that name or destination (`mesh.hosts` of nailgun.yaml),
          else \(SSHReverse.defaultPort): each machine tunneling to the same host needs its own. `back` there opens a
          shell back here; both stay awake while it is open.
          """, passThrough: true),
      .init(
        name: "back", aliases: ["b"], summary: "On the host of a tunnel, open a shell back on the machine it came from",
        detail: "\n\nOn the host of a tunnel, open a shell back on the machine it came from.", passThrough: true),
      .init(
        name: "rotate", aliases: ["ro"], summary: "Replace ssh keys with new ones whose passphrase is in the keychain",
        detail: """
          [key...]

          Replace each key of ~/.ssh named (every key used by a host of the ssh config without any) with a new
          ed25519 key protected by a random passphrase, kept in the login keychain (`ssh-add --apple-use-keychain`,
          `UseKeychain yes` added to ~/.ssh/config). The new key is added where the old one signs in (GitHub through
          `gh`, which needs the `admin:public_key` scope; each host's authorized_keys through the old key), tried,
          then the old key is removed there and here. A failure keeps the old key.
          """, passThrough: true),
    ])
}
