import Foundation

/// A hierarchical `gcloud`-style command tree with inline aliases in usage, multi-level alias expansion (e.g.
/// `r a` -> `repositories add`), and `<command|group> --help` / `help <path...>`.
public struct CommandTree: Sendable {
  /// One command or command group in the tree.
  public struct Node: Sendable {
    public var name: String
    public var aliases: [String]
    /// One-line summary shown in the parent's usage listing.
    public var summary: String
    /// Full usage and description shown by `<path> --help`, starting with its synopsis after `<program> <path>`.
    public var detail: String
    /// Subcommands when this node is a group (or a command with subcommands such as `create`).
    public var children: [Node]
    /// Whether this node can run directly without naming a child (true for leaf commands and `create`).
    public var runnable: Bool
    /// When true, only a lone `--help` / `-h` after the command shows its help; other flags pass through.
    public var passThrough: Bool

    /// Returns a leaf command node.
    public init(
      name: String, aliases: [String] = [], summary: String, detail: String, passThrough: Bool = false
    ) {
      self.name = name
      self.aliases = aliases
      self.summary = summary
      self.detail = detail
      self.children = []
      self.runnable = true
      self.passThrough = passThrough
    }

    /// Returns a command group node (or a runnable command with subcommands when `runnable` is true).
    public init(
      name: String, aliases: [String] = [], summary: String, detail: String = "", children: [Node],
      runnable: Bool = false
    ) {
      self.name = name
      self.aliases = aliases
      self.summary = summary
      self.detail = detail
      self.children = children
      self.runnable = runnable
      self.passThrough = false
    }

    /// Returns `"name (a, b)"` when the node has aliases, else `"name"`.
    public var label: String {
      return aliases.isEmpty ? name : "\(name) (\(aliases.joined(separator: ", ")))"
    }

    /// Returns whether `token` matches this node's name or one of its aliases.
    public func matches(_ token: String) -> Bool {
      return token == name || aliases.contains(token)
    }

    /// Returns the child matching `token`, by name or alias.
    public func child(matching token: String) -> Node? {
      return children.first { $0.matches(token) }
    }
  }

  /// The root footer's line telling how to see a command's help.
  public static let detailsHint = "Run `<command> --help` (or `help <command>`) for details on a command."

  /// Top-level nodes: commands (`children.isEmpty || runnable`) and groups (`!children.isEmpty && !runnable`).
  public var nodes: [Node]
  /// Footer appended to the root usage.
  public var footer: String

  /// Returns a command tree with top-level `nodes` and root `footer`.
  public init(nodes: [Node], footer: String = "") {
    self.nodes = nodes
    self.footer = footer
  }

  /// Expands aliases at every command/subcommand level of `arguments` (including after a leading `help`).
  public func expand(_ arguments: [String]) -> [String] {
    guard let first = arguments.first else {
      return arguments
    }
    if first == "help" {
      return ["help"] + expandPath(Array(arguments.dropFirst()))
    }
    return expandPath(arguments)
  }

  private func expandPath(_ arguments: [String]) -> [String] {
    var result = arguments
    var candidates = nodes
    var current: Node?
    var index = 0
    while index < result.count {
      guard let matched = candidates.first(where: { $0.matches(result[index]) }) else {
        break
      }
      result[index] = matched.name
      current = matched
      candidates = matched.children
      index += 1
    }
    guard let current else {
      return result
    }
    return Array(result.prefix(index)) + FlagShorts.expand(Array(result.dropFirst(index)), for: current)
  }

  /// Returns the canonical command path whose help `arguments` (already expanded) ask for, or `nil` when they run a
  /// command. An empty path `[]` means the root usage.
  public func helpPath(_ arguments: [String]) -> [String]? {
    guard let first = arguments.first else {
      return []
    }
    if Self.isHelp(first) {
      return []
    }
    if first == "help" {
      return Array(arguments.dropFirst())
    }
    var path: [String] = []
    var current: Node?
    var candidates = nodes
    var index = 0
    while index < arguments.count {
      guard let matched = candidates.first(where: { $0.matches(arguments[index]) }) else {
        break
      }
      path.append(matched.name)
      current = matched
      candidates = matched.children
      index += 1
    }
    guard let node = current else {
      return nil
    }
    let rest = Array(arguments.dropFirst(index))
    if !node.runnable && rest.isEmpty {
      return path
    }
    let options = rest.prefix { $0 != "--" }
    if node.passThrough {
      return rest.count == 1 && Self.isHelp(rest[0]) ? path : nil
    }
    if options.contains(where: Self.isHelp) {
      return path
    }
    return nil
  }

  /// What `dispatch` found `arguments` to ask for.
  public enum Dispatch: Equatable, Sendable {
    /// Print `text`, the usage asked for (to stdout), then exit with `status`: 1 without any argument, else 0.
    case help(text: String, status: Int32)
    /// Fail with `text` (to stderr): no command of that name, followed by the usage.
    case unknown(text: String)
    /// Run the top-level `command`, by its canonical name, with the arguments after it, their aliases expanded.
    case run(command: String, arguments: [String])
  }

  /// Returns what `arguments` ask of a CLI built on this tree, `program` naming it in the usage: its help (`--help`,
  /// `-h`, `help [path...]`, or nothing), a command to run, or a command it does not have.
  public func dispatch(_ arguments: [String], program: String) -> Dispatch {
    let expanded = expand(arguments)
    if let path = helpPath(expanded) {
      guard let text = renderUsage(for: path, program: program) else {
        return .unknown(text: "No command \(path.joined(separator: " "))\n\n" + renderRoot(program: program))
      }
      return .help(text: text, status: expanded.isEmpty ? 1 : 0)
    }
    guard let first = expanded.first, let node = nodes.first(where: { $0.matches(first) }) else {
      return .unknown(text: "No command \(arguments.first ?? "")\n\n" + renderRoot(program: program))
    }
    return .run(command: node.name, arguments: Array(expanded.dropFirst()))
  }

  /// Returns `arguments` (aliases expanded) with a `help <path...>` naming a command of `delegated`, one that shows
  /// its own tree's help (e.g. `mesh`, `utils ssh`), turned into that command's own `help`, e.g. `help mesh sync` into
  /// `mesh help sync`; else `arguments` as they are.
  public static func delegatingHelp(_ arguments: [String], to delegated: [[String]]) -> [String] {
    guard arguments.first == "help" else {
      return arguments
    }
    let path = Array(arguments.dropFirst())
    guard let command = delegated.first(where: { path.starts(with: $0) }) else {
      return arguments
    }
    return command + ["help"] + path.dropFirst(command.count)
  }

  /// Returns the group of `arguments` (aliases expanded) and the word after it that names none of its commands, e.g.
  /// `(["todo"], "nope")` for `todo nope`; `nil` when every word names a command, or the first is an option or
  /// is handed to a command parsing its own arguments.
  public func unknownCommand(_ arguments: [String]) -> (group: [String], word: String)? {
    var candidates = nodes
    var path: [String] = []
    for argument in arguments {
      if argument.hasPrefix("-") {
        return nil
      }
      guard let matched = candidates.first(where: { $0.matches(argument) }) else {
        return path.isEmpty ? nil : (path, argument)
      }
      if matched.passThrough || matched.children.isEmpty {
        return nil
      }
      path.append(matched.name)
      candidates = matched.children
    }
    return nil
  }

  /// Returns the help `arguments` (aliases expanded) ask for, with the exit status to end with: the root usage and 1
  /// without arguments, the usage of the command or group named after `help`, or before a `--help`, and 0; an
  /// unknown one's error and the root usage, and 1. Nil when `arguments` run a command.
  public func help(_ arguments: [String], program: String) -> (text: String, status: Int32)? {
    let root = renderUsage(for: [], program: program) ?? ""
    if arguments.isEmpty {
      return (root, 1)
    }
    guard let path = helpPath(arguments) else {
      return nil
    }
    guard let text = renderUsage(for: path, program: program) else {
      return ("No command \(path.joined(separator: " "))\n\n\(root)", 1)
    }
    return (text, 0)
  }

  /// Returns the node at canonical `path`, or `nil` when `path` is unknown.
  public func node(at path: [String]) -> Node? {
    var candidates = nodes
    var current: Node?
    for part in path {
      guard let matched = candidates.first(where: { $0.matches(part) }) else {
        return nil
      }
      current = matched
      candidates = matched.children
    }
    return current
  }

  /// Renders the usage text for `path` (`[]` for root), or `nil` when `path` does not name a command or group.
  public func renderUsage(for path: [String], program: String) -> String? {
    if path.isEmpty {
      return renderRoot(program: program)
    }
    guard let target = node(at: path) else {
      return nil
    }
    let full = ([program] + path).joined(separator: " ")
    var lines: [String] = []
    if !target.runnable {
      lines.append("Usage: \(full) <command> [options]")
      lines.append("")
      lines.append(target.summary)
      if !target.aliases.isEmpty {
        lines.append("Aliases: \(target.aliases.joined(separator: ", "))")
      }
      if !target.detail.isEmpty {
        lines.append("")
        lines.append(target.detail)
      }
      lines.append("")
      lines.append("Commands:")
      lines.append(contentsOf: Self.formatRows(target.children))
      lines.append("")
      lines.append("Run `\(full) <command> --help` for details on a command.")
      return lines.joined(separator: "\n")
    }
    if target.detail.isEmpty {
      lines.append("Usage: \(full)")
      lines.append("")
      lines.append(target.summary)
    } else {
      lines.append("Usage: \(full)" + (target.detail.hasPrefix("\n") ? "" : " ") + target.detail)
    }
    if !target.aliases.isEmpty {
      lines.append("")
      lines.append("Aliases: \(target.aliases.joined(separator: ", "))")
    }
    let shorts = FlagShorts.shorts(of: target)
    if !shorts.isEmpty {
      lines.append("")
      lines.append(
        "Flags: " + shorts.sorted { $0.key < $1.key }.map { "-\($0.value) (--\($0.key))" }.joined(separator: ", "))
    }
    if !target.children.isEmpty {
      lines.append("")
      lines.append("Subcommands:")
      lines.append(contentsOf: Self.formatRows(target.children))
      lines.append("")
      lines.append("Run `\(full) <subcommand> --help` for details on a subcommand.")
    }
    return lines.joined(separator: "\n")
  }

  private func renderRoot(program: String) -> String {
    let commands = nodes.filter { $0.runnable }
    let groups = nodes.filter { !$0.runnable }
    var lines = ["Usage: \(program) <command|group> [options]"]
    if !commands.isEmpty {
      lines.append("")
      lines.append("Commands:")
      lines.append(contentsOf: Self.formatRows(commands))
    }
    if !groups.isEmpty {
      lines.append("")
      lines.append("Groups:")
      lines.append(contentsOf: Self.formatRows(groups))
    }
    if !footer.isEmpty {
      lines.append("")
      lines.append(footer)
    }
    return lines.joined(separator: "\n")
  }

  private static func formatRows(_ nodes: [Node]) -> [String] {
    let width = max(24, (nodes.map { $0.label.count }.max() ?? 0) + 2)
    return nodes.map { node in
      let pad = String(repeating: " ", count: max(2, width - node.label.count))
      return "  \(node.label)\(pad)\(node.summary)"
    }
  }

  private static func isHelp(_ argument: String) -> Bool {
    return argument == "--help" || argument == "-h"
  }
}
