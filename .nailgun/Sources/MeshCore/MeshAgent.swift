import Foundation

/// An agent running in Herdr on a machine of the mesh, read from a line of `space.agents` (`SpaceMeshAgents`):
/// `<address> · <space> · <app> <status>`. The board of the iOS app orders them by what they need, as herdrup's
/// agent groups do: blocked first (needs you), then working, done, idle.
public struct MeshAgent: Equatable, Hashable, Sendable {
  public var machine: String
  public var address: String
  public var space: String
  public var app: String
  public var status: String

  public init(machine: String, address: String, space: String, app: String, status: String) {
    self.machine = machine
    self.address = address
    self.space = space
    self.app = app
    self.status = status
  }

  /// Returns the agent of `line`, a reply line of `space.agents` from `machine`, nil when it is not one.
  public static func parse(_ line: String, machine: String) -> MeshAgent? {
    let parts = line.components(separatedBy: " · ")
    guard parts.count == 3, isAddress(parts[0]) else {
      return nil
    }
    let words = parts[2].split(separator: " ")
    guard let status = words.last, words.count >= 2 else {
      return nil
    }
    return MeshAgent(
      machine: machine, address: parts[0], space: parts[1], app: words.dropLast().joined(separator: " "),
      status: String(status))
  }

  /// Returns whether `text` is a Herdr terminal address, safe to put in a command line: `t7`, a name, or
  /// `machine/t7` for a terminal of a machine Herdr reaches.
  public static func isAddress(_ text: String) -> Bool {
    return !text.isEmpty
      && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_/".contains($0)) }
  }

  /// Its place on the board: what needs the user first.
  public var rank: Int {
    switch status {
    case "blocked": return 0
    case "working": return 1
    case "done": return 2
    case "idle": return 3
    default: return 4
    }
  }

  /// The command attaching a terminal to it on its machine, through a login shell, `~/.local/bin` (where `hc` is
  /// installed) added to its `PATH`, which only an interactive shell's config may set.
  public var attachCommand: String {
    return "exec \"${SHELL:-/bin/sh}\" -l -c 'PATH=\"$HOME/.local/bin:$PATH\" exec hc attach \(address)'"
  }

  /// The command a new shell runs on a machine: a new Herdr terminal there, labeled with the `catchall` space so the
  /// sync shows it in its Herdr space, attached; the login shell where Herdr's `hc` is missing.
  public static let newShellCommand =
    "exec \"${SHELL:-/bin/sh}\" -l -c 'PATH=\"$HOME/.local/bin:$PATH\"; if command -v hc >/dev/null 2>&1; then "
    + "t=$(hc run --bg --json --no-parent --cwd \"$HOME\" --label jm.space=catchall "
    + "| sed -n \"s/.*\\\"address\\\":\\\"\\([^\\\"]*\\)\\\".*/\\1/p\"); "
    + "if [ -n \"$t\" ]; then exec hc attach \"$t\"; fi; fi; exec \"${SHELL:-/bin/sh}\" -l'"

  /// Returns `agents` in the board's order: by rank, then machine, space and address.
  public static func board(_ agents: [MeshAgent]) -> [MeshAgent] {
    return agents.sorted {
      ($0.rank, $0.machine, $0.space, $0.address) < ($1.rank, $1.machine, $1.space, $1.address)
    }
  }
}
