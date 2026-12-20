import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// `mesh <command>`: the machines whose nodes link over ssh to share events, e.g. pausing the music everywhere, the
/// same in `nailgun` and `stapler`. On a Mac, nailgun's daemon runs this machine's node; elsewhere `mesh daemon` does.
public enum MeshCLI {
  /// Runs `arguments` (without `mesh`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String) -> Int32 {
    let usage = """
      Usage: \(program) <command> [options]

      The hosts are the `mesh` setting of the private nailgun.yaml: `name` (this machine's, its short host name by
      default) and `hosts`, each `name` (that machine's), `destination` (its ssh destination, `name` by default),
      `options` (more ssh options) and `command` (`\(MeshSettings.Host.defaultCommand)` by default). Run
      `stapler ssh key <destination>` once per host, to make and copy this machine's key for it.

      Commands:
        status [--json]           Print the machines of the mesh and their links, and the hosts down (alias st)
        send <event> [args...]    Send an event to every machine, this one included, e.g. audio.pause (alias s)
        sync [--others]           Sync the dotfiles here (`git sync`, unless --others), then pull them on every other
                                  machine (`git sync --pull-only`), whose post-pull hooks rebuild nailgun (alias sy)
        serve                     Bridge stdin and stdout to this machine's node: what ssh runs for another node
        daemon                    Run this machine's node, where nailgun's daemon does not (e.g. on Linux): it
                                  answers `sync` only
        help                      Show this help
      """
    let commands = ["st": "status", "s": "send", "sy": "sync"]
    let command = arguments.first.map { commands[$0] ?? $0 }
    if command == nil || command == "help" || arguments.contains("--help") || arguments.contains("-h") {
      print(usage)
      return command == nil ? 1 : 0
    }
    let rest = Array(arguments.dropFirst())
    do {
      switch command {
      case "status":
        let status = try status()
        if rest.contains("--json") {
          let encoder = JSONEncoder()
          encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
          print(String(decoding: try encoder.encode(status), as: UTF8.self))
        } else {
          print(status.text())
        }
        return 0
      case "send":
        guard let event = rest.first else {
          return fail("Usage: \(program) send <event> [args...]")
        }
        try send(event, arguments: Array(rest.dropFirst()))
        return 0
      case "sync":
        return try sync(here: !rest.contains("--others"))
      case "serve":
        return try serve()
      case "daemon":
        return try daemon()
      default:
        return fail("No command \(arguments[0])\n\n\(usage)")
      }
    } catch {
      return fail("\(error)")
    }
  }

  /// Returns the status of this machine's node.
  public static func status(socketPath: String = MeshSettings.socketPath) throws -> MeshStatus {
    let request = MeshMessage(kind: .status, from: "\(MeshSettings.defaultName())-status")
    let answer = try UnixSocket.exchange(path: socketPath, payload: request.line(), timeout: 5) { data in
      data.split(separator: UInt8(ascii: "\n")).contains { MeshMessage.parse(Data($0))?.kind == .status }
    }
    for line in answer.split(separator: UInt8(ascii: "\n")) {
      if let message = MeshMessage.parse(Data(line)), message.kind == .status,
        let json = message.arguments?.first,
        let status = try? JSONDecoder().decode(MeshStatus.self, from: Data(json.utf8))
      {
        return status
      }
    }
    throw MeshFailure(description: "No status from the mesh node at \(socketPath)")
  }

  /// Sends `event` to every machine through this machine's node, which does it too.
  public static func send(_ event: String, arguments: [String], socketPath: String = MeshSettings.socketPath) throws {
    let message = MeshMessage(
      kind: .event, from: MeshSettings.defaultName(), event: event, arguments: arguments)
    _ = try UnixSocket.exchange(path: socketPath, payload: message.line(), timeout: 5)
  }

  /// Syncs the dotfiles here unless not `here`, then asks every other machine to pull them, printing each one's reply
  /// as it comes; fails when the sync here or a pull fails, or a machine does not answer.
  public static func sync(here: Bool) throws -> Int32 {
    if here {
      let status = try MeshHomeSync.syncHere()
      guard status == 0 else {
        return fail("The sync here failed (\(status)): not syncing the other machines")
      }
    }
    FileHandle.standardError.write(Data("Pulling the dotfiles on the other machines…\n".utf8))
    var failed = false
    let request = MeshMessage(kind: .request, from: MeshSettings.defaultName(), event: MeshHomeSync.event)
    try UnixSocket.stream(path: MeshSettings.socketPath, payload: request.line()) { line in
      guard let message = MeshMessage.parse(line) else {
        return
      }
      switch message.kind {
      case .reply:
        let arguments = message.arguments ?? []
        failed = failed || arguments.first != "ok"
        let detail = arguments.dropFirst().joined(separator: "\n").replacingOccurrences(of: "\n", with: "\n  ")
        print("\(arguments.first == "ok" ? "✓" : "✗") \(message.from)\n  \(detail)")
      case .done:
        for machine in message.peers ?? [] {
          failed = true
          print("✗ \(machine): no answer")
        }
      default:
        break
      }
    }
    return failed ? 1 : 0
  }

  /// Copies stdin to this machine's node and what it answers to stdout until either closes.
  private static func serve() throws -> Int32 {
    let socket = try UnixSocket.connected(path: MeshSettings.socketPath)
    Thread {
      var chunk = [UInt8](repeating: 0, count: 65_536)
      while true {
        let count = read(STDIN_FILENO, &chunk, chunk.count)
        guard count > 0, (try? UnixSocket.send(Data(chunk[0..<count]), to: socket, name: "mesh")) != nil else {
          break
        }
      }
      shutdown(socket, Int32(SHUT_WR))
    }.start()
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        break
      }
      FileHandle.standardOutput.write(Data(chunk[0..<count]))
    }
    return 0
  }

  /// Runs this machine's node, relaying the other machines' events without doing them, until killed.
  private static func daemon() throws -> Int32 {
    let settings = try MeshSettings.load() ?? MeshSettings()
    let node = MeshNode(settings: settings) { message, level in
      FileHandle.standardError.write(Data("[\(level)] \(message)\n".utf8))
    }
    node.onEvent = { event, _, _, reply in
      if event == MeshHomeSync.event {
        MeshHomeSync.handle(reply: reply)
      }
    }
    try node.start()
    dispatchMain()
  }

  private static func fail(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return 1
  }
}
