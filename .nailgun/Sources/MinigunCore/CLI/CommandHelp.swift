import Foundation

/// The help and short aliases of a command line with subcommands (`nailgun`, `space`): `<command> --help` (or `-h`,
/// or `help <command>`) prints the command's entries of the usage, and a short alias runs its command, e.g.
/// `nailgun s a` for `nailgun space arrange`.
public struct CommandHelp: Sendable {
  /// The full command name of each short alias.
  public var aliases: [String: String]
  /// The commands taking another command's arguments, e.g. `git`: only a lone `--help` is theirs.
  public var passThrough: Set<String>

  /// Returns the help of commands with `aliases`, `passThrough` ones only answering a lone `--help`.
  public init(aliases: [String: String], passThrough: Set<String> = []) {
    self.aliases = aliases
    self.passThrough = passThrough
  }

  /// Returns `arguments` with a short alias in first place replaced by its command.
  public func expand(_ arguments: [String]) -> [String] {
    guard let first = arguments.first, let command = aliases[first] else {
      return arguments
    }
    return [command] + arguments.dropFirst()
  }

  /// Returns the command whose help `arguments` (expanded) ask for: `<command> --help`, `<command> -h` (before any
  /// `--`), or `help <command>`; nil when they ask for none.
  public func helpTopic(_ arguments: [String]) -> String? {
    guard let command = arguments.first else {
      return nil
    }
    if command == "help" {
      return arguments.dropFirst().first.map { aliases[$0] ?? $0 }
    }
    let rest = Array(arguments.dropFirst())
    let options = rest.prefix { $0 != "--" }
    if passThrough.contains(command) {
      return rest.count == 1 && Self.isHelp(rest[0]) ? command : nil
    }
    return options.contains(where: Self.isHelp) ? command : nil
  }

  private static func isHelp(_ argument: String) -> Bool {
    return argument == "--help" || argument == "-h"
  }

  /// Returns the entries of `command` in `usage`: each line naming it first (`a|b` naming both) at the commands'
  /// indent, with the lines under it, and its aliases; nil when the usage has none.
  public func entries(of command: String, in usage: String) -> String? {
    let indent = 2
    var picked: [String] = []
    var inside = false
    for line in usage.components(separatedBy: "\n") {
      let body = line.dropFirst(indent)
      let isEntry = line.hasPrefix(String(repeating: " ", count: indent)) && body.first.map { $0 != " " } == true
      if isEntry {
        let name = body.split(separator: " ").first.map(String.init) ?? ""
        inside = name.split(separator: "|").contains { $0 == command }
      } else if line.trimmingCharacters(in: .whitespaces).isEmpty || !line.hasPrefix("   ") {
        inside = false
      }
      if inside {
        picked.append(line)
      }
    }
    guard !picked.isEmpty else {
      return nil
    }
    let short = aliases.filter { $0.value == command }.keys.sorted()
    return picked.joined(separator: "\n") + (short.isEmpty ? "" : "\n\nAlias: " + short.joined(separator: ", "))
  }

  /// Returns the aliases as the usage lists them, by command: `a arrange, ad add, ...`.
  public var listing: String {
    return aliases.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }
      .map { "\($0.key) \($0.value)" }.joined(separator: ", ")
  }
}
