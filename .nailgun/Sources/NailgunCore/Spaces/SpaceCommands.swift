import Foundation
import MinigunCore

/// A `space` command nailgun's UI offers (hyper + x and the Spaces menu).
public struct SpaceCommand: Equatable, Sendable {
  /// How it runs.
  public enum Kind: Equatable, Sendable {
    /// `space <arguments>` with its prompts answered by nailgun's picker.
    case cli([String])
    /// A shell alias needing a terminal, e.g. `msg`, run in a new Herdr tab of the space.
    case terminal(String)
    /// Picks a space and shows it in Herdr.
    case open
  }

  /// Its action name, `spaces.<id>`.
  public var id: String
  public var title: String
  public var kind: Kind
  /// Whether it acts on a space: the focused window's, else picked.
  public var needsSpace: Bool
  /// The title of the text to ask for its argument first, e.g. the PR URL of `review`.
  public var asks: String?

  /// Returns a command.
  public init(id: String, title: String, kind: Kind, needsSpace: Bool, asks: String? = nil) {
    self.id = id
    self.title = title
    self.kind = kind
    self.needsSpace = needsSpace
    self.asks = asks
  }

  /// The `space` CLI group it belongs to, e.g. `agents` for `agents resume`, nil for a command of the space itself,
  /// e.g. `delete`.
  public var group: String? {
    switch kind {
    case .cli(let arguments):
      return arguments.first.flatMap { SpaceCommands.groups.map(\.name).contains($0) ? $0 : nil }
    case .terminal:
      return "agents"
    case .open:
      return "herdr"
    }
  }

  /// The `space` command it runs first, e.g. `delete` for `delete --done`, nil for one run otherwise.
  var command: String? {
    return path.first
  }

  /// The `space` command path it runs, its arguments before the first flag, e.g. `["agents", "resume"]` for
  /// `agents resume --all`, empty for one run otherwise.
  public var path: [String] {
    guard case .cli(let arguments) = kind else {
      return []
    }
    return Array(arguments.prefix { !$0.hasPrefix("-") })
  }

  /// Returns the `space` arguments: the command's, then the `answer` asked for, then `--space` when it acts on one
  /// and `space` is known (else the command asks), and the JSON prompts.
  public func arguments(space: String?, answer: String?) -> [String] {
    guard case .cli(let base) = kind else {
      return []
    }
    var arguments = base + (answer.map { [$0] } ?? [])
    if needsSpace, let space {
      arguments += ["--space", space]
    }
    return arguments + ["--prompts", "json"]
  }

  /// Returns `arguments` of `space cd` starting in the space of the Herdr terminal `terminal` (`--terminal`) rather
  /// than among every space (`--all`); unchanged without a terminal or for another command.
  public func arguments(_ arguments: [String], startingAt terminal: String?) -> [String] {
    guard id == "cd", let terminal, !terminal.isEmpty else {
      return arguments
    }
    return arguments.filter { $0 != "--all" } + ["--terminal", terminal]
  }
}

/// The space commands of nailgun's UI.
public enum SpaceCommands {
  /// Every command, in the Spaces menu's order.
  public static let all: [SpaceCommand] = [
    SpaceCommand(id: "create", title: "Create Space…", kind: .cli(["create", "--show"]), needsSpace: false),
    SpaceCommand(
      id: "create-from-checkout", title: "Create a Space from a Checkout…",
      kind: .cli(["create", "--from-checkout", "--show"]), needsSpace: false),
    SpaceCommand(id: "open", title: "Open Space…", kind: .open, needsSpace: false),
    SpaceCommand(
      id: "cd", title: "Go to a Space, a Repository, an Agent or a Link…", kind: .cli(["cd", "--switch", "--all"]),
      needsSpace: false),
    SpaceCommand(
      id: "resume-all", title: "Resume Any Session…", kind: .cli(["agents", "resume", "--all"]), needsSpace: false),
    SpaceCommand(
      id: "review", title: "Review a Pull Request…", kind: .cli(["create", "review"]), needsSpace: false,
      asks: "Pull request URL"
    ),
    SpaceCommand(
      id: "checkout", title: "Check Out a Pull Request…", kind: .cli(["prs", "checkout"]), needsSpace: false,
      asks: "Pull request URL"),
    SpaceCommand(
      id: "intake", title: "Start Work From a Request (Intake)…", kind: .cli(["create", "intake"]), needsSpace: false,
      asks: "Slack URL, URL or text"),
    SpaceCommand(id: "restore", title: "Restore an Archived Space…", kind: .cli(["restore"]), needsSpace: false),
    SpaceCommand(
      id: "prune", title: "Remove Idle Scratch Spaces and Merged Ones…", kind: .cli(["prune", "--archive"]),
      needsSpace: false),
    SpaceCommand(id: "rename-all", title: "Rename Every Space", kind: .cli(["rename", "--all"]), needsSpace: false),
    SpaceCommand(id: "sync-all", title: "Sync Every Space", kind: .cli(["sync", "--all"]), needsSpace: false),
    SpaceCommand(
      id: "status", title: "Status of Every Space, Removing the Done Ones…", kind: .cli(["status", "--remove"]),
      needsSpace: false),
    SpaceCommand(
      id: "layout", title: "Every Space with Its Herdr Panes (JSON)", kind: .cli(["herdr", "layout", "--json"]),
      needsSpace: false),
    SpaceCommand(
      id: "arrange", title: "Arrange Herdr After the Spaces", kind: .cli(["herdr", "arrange"]), needsSpace: false),
    SpaceCommand(
      id: "arrange-ask", title: "Arrange Herdr, Asking About the Spaces Without Panes…",
      kind: .cli(["herdr", "arrange", "--ask-missing"]), needsSpace: false),
    SpaceCommand(id: "rm-done", title: "Remove a Done Space…", kind: .cli(["delete", "--done"]), needsSpace: false),
    SpaceCommand(id: "rm-pick", title: "Remove Spaces…", kind: .cli(["delete", "--all"]), needsSpace: false),
    SpaceCommand(id: "add", title: "Add Repositories…", kind: .cli(["repositories", "add"]), needsSpace: true),
    SpaceCommand(id: "agent", title: "Start an Agent", kind: .terminal("msg"), needsSpace: true),
    SpaceCommand(id: "handoff", title: "Hand Off to an Agent", kind: .cli(["agents", "handoff"]), needsSpace: true),
    SpaceCommand(id: "resume", title: "Resume a Session…", kind: .cli(["agents", "resume"]), needsSpace: true),
    SpaceCommand(
      id: "resume-last", title: "Reopen Its Last Sessions", kind: .cli(["agents", "resume", "--last"]),
      needsSpace: true),
    SpaceCommand(
      id: "send", title: "Prompt One of Its Agents…", kind: .cli(["agents", "send"]), needsSpace: true, asks: "Prompt"),
    SpaceCommand(
      id: "buffer", title: "Buffer a Prompt for One of Its Agents…", kind: .cli(["agents", "prompts", "add"]),
      needsSpace: true, asks: "Prompt"),
    SpaceCommand(
      id: "submit-idle", title: "Send Its Buffered Prompts Once the Agent Is Idle",
      kind: .cli(["agents", "prompts", "submit", "--when-idle"]), needsSpace: true),
    SpaceCommand(
      id: "context", title: "Add a Context…", kind: .cli(["contexts", "add"]), needsSpace: true,
      asks: "URL or directory"),
    SpaceCommand(
      id: "transition", title: "Transition the Ticket…", kind: .cli(["tasks", "transition"]), needsSpace: true),
    SpaceCommand(
      id: "start", title: "Start Its Tickets (To Do to In Progress)", kind: .cli(["tasks", "transition", "--start"]),
      needsSpace: true),
    SpaceCommand(
      id: "snooze", title: "Snooze Until a Review or a Ticket Change", kind: .cli(["snooze"]), needsSpace: true),
    SpaceCommand(
      id: "snooze-many", title: "Snooze Several Spaces…", kind: .cli(["snooze", "--all"]), needsSpace: false),
    SpaceCommand(id: "wake", title: "Wake the Space", kind: .cli(["wake"]), needsSpace: true),
    SpaceCommand(id: "browse", title: "Browse the Ticket or a PR…", kind: .cli(["browse"]), needsSpace: true),
    SpaceCommand(id: "changes", title: "Open a Changed File…", kind: .cli(["changes", "--open"]), needsSpace: true),
    SpaceCommand(id: "sync", title: "Sync", kind: .cli(["sync"]), needsSpace: true),
    SpaceCommand(id: "rename", title: "Rename the Space…", kind: .cli(["rename"]), needsSpace: true),
    SpaceCommand(
      id: "rename-directory", title: "Rename the Space and Its Directory…", kind: .cli(["rename", "--directory"]),
      needsSpace: true),
    SpaceCommand(id: "move", title: "Move Repositories…", kind: .cli(["repositories", "move"]), needsSpace: true),
    SpaceCommand(id: "merge", title: "Merge Its Pull Requests…", kind: .cli(["prs", "merge"]), needsSpace: true),
    SpaceCommand(id: "rm", title: "Remove the Space…", kind: .cli(["delete"]), needsSpace: true),
    SpaceCommand(
      id: "rm-keep", title: "Remove the Space, Keeping Its Tickets…", kind: .cli(["delete", "--keep-tickets"]),
      needsSpace: true),
  ]

  /// The groups of the `space` CLI, e.g. `repositories`, in its order, each with the title nailgun shows it under.
  public static let groups: [(name: String, title: String)] = SpaceCLI.commandTree.nodes.filter {
    !$0.children.isEmpty
  }.map { ($0.name, title(ofGroup: $0.name)) }

  /// Returns the title of the group `name`, e.g. `Pull Requests` for `prs`.
  public static func title(ofGroup name: String) -> String {
    return name == "prs" ? "Pull Requests" : name.prefix(1).uppercased() + name.dropFirst()
  }

  /// Returns `commands` grouped as the `space` CLI is, in its order: each command with subcommands (e.g. `create`,
  /// `repositories`) a group of its commands, the space's own commands between them (group nil), the groups without a
  /// command left out.
  public static func grouped(_ commands: [SpaceCommand]) -> [(group: String?, commands: [SpaceCommand])] {
    var result: [(group: String?, commands: [SpaceCommand])] = []
    var listed = Set<String>()
    func append(_ group: String?, _ members: [SpaceCommand]) {
      guard !members.isEmpty else {
        return
      }
      listed.formUnion(members.map(\.id))
      if group == nil, let last = result.last, last.group == nil {
        result[result.count - 1].commands += members
      } else {
        result.append((group, members))
      }
    }
    for node in SpaceCLI.commandTree.nodes {
      if node.children.isEmpty {
        append(nil, commands.filter { $0.group == nil && $0.command == node.name })
      } else {
        append(node.name, commands.filter { $0.group == node.name })
      }
    }
    append(nil, commands.filter { !listed.contains($0.id) })
    return result
  }

  /// Returns `commands` (those of one group of `grouped`) gathered by the command they run, `depth` deep in its path
  /// (0 for the space's own commands, 1 in a group): those running the same one with other flags (e.g. `sync` and
  /// `sync --all`) under its name, where the first of them is, the others alone (nil).
  public static func byCommand(_ commands: [SpaceCommand], depth: Int) -> [(command: String?, commands: [SpaceCommand])]
  {
    let key = { (command: SpaceCommand) in command.path.count > depth ? command.path[depth] : nil }
    var counts: [String: Int] = [:]
    for command in commands {
      if let name = key(command) {
        counts[name, default: 0] += 1
      }
    }
    var result: [(command: String?, commands: [SpaceCommand])] = []
    for command in commands {
      guard let name = key(command), counts[name, default: 0] > 1 else {
        result.append((nil, [command]))
        continue
      }
      if let index = result.firstIndex(where: { $0.command == name }) {
        result[index].commands.append(command)
      } else {
        result.append((name, [command]))
      }
    }
    return result
  }

  /// Returns the commands hyper + x offers: those acting on the space of the focused window when it is in one, else
  /// those making or opening one.
  public static func offered(inSpace: Bool) -> [SpaceCommand] {
    return all.filter { $0.needsSpace == inSpace }
  }

  /// Returns the command named `id`.
  public static func command(_ id: String) -> SpaceCommand? {
    return all.first { $0.id == id }
  }
}
