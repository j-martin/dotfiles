import Foundation

/// The shorthands of the flags of every command, e.g. `-f` for `--force`: the same one for the same flag everywhere
/// (`canonical`), a command overriding it where two of its flags would clash (its synopsis naming another, e.g.
/// `--open|-o`). `CommandTree.expand` turns a command's shorthands into their flags before the command parses them.
public enum FlagShorts {
  /// The shorthand of each flag, by its name without `--`.
  public static let canonical: [String: String] = [
    "account": "a",
    "ack": "k",
    "agent": "g",
    "all": "a",
    "answered": "A",
    "archive": "A",
    "archived": "A",
    "ask-missing": "q",
    "base": "b",
    "check": "c",
    "clear": "c",
    "close-caller": "c",
    "close-unmanaged": "c",
    "command": "c",
    "days": "d",
    "details": "d",
    "directories": "d",
    "directory": "d",
    "done": "d",
    "draft": "d",
    "dry-run": "n",
    "editor": "e",
    "field": "F",
    "file": "f",
    "find": "f",
    "focus": "f",
    "follow": "f",
    "force": "f",
    "from": "f",
    "from-checkout": "F",
    "holding": "h",
    "idle": "i",
    "install": "i",
    "keep": "k",
    "keep-strays": "k",
    "keep-tickets": "k",
    "last": "l",
    "lines": "n",
    "list": "L",
    "local": "l",
    "machines": "m",
    "multi": "m",
    "name": "n",
    "new": "n",
    "no-agent": "G",
    "no-home-root": "H",
    "no-repositories": "R",
    "no-show": "N",
    "no-sync": "N",
    "note": "n",
    "notes": "n",
    "open": "o",
    "open-missing": "m",
    "origin": "O",
    "others": "O",
    "pending": "p",
    "pick-child": "p",
    "port": "p",
    "questions": "q",
    "refresh": "r",
    "remove": "r",
    "repository": "r",
    "return-to": "r",
    "root": "r",
    "scope": "c",
    "select": "s",
    "service": "s",
    "short": "s",
    "show": "S",
    "space": "s",
    "standalone": "s",
    "start": "S",
    "summary": "s",
    "synchronous": "s",
    "tab": "t",
    "terminal": "t",
    "title": "t",
    "to": "t",
    "training": "t",
    "type": "t",
    "until": "u",
    "vault": "V",
    "watch": "w",
    "when-idle": "w",
    "write": "w",
    "yes": "y",
  ]

  /// The flags `OutputFormat` reads before any command, with their shorthands.
  static let handledEarlier: Set<String> = ["output", "json"]

  /// A flag a synopsis names, with the shorthand it gives it, if any.
  public struct Flag: Equatable, Sendable {
    public var name: String
    public var short: String?
    /// Whether a value follows it, `--name <value>`.
    public var valued = false
  }

  /// Returns the flags `synopsis` names, `--name`, maybe followed by `|-x`, in order, each once.
  public static func flags(in synopsis: String) -> [Flag] {
    var flags: [Flag] = []
    let characters = Array(synopsis)
    var index = 0
    while index + 2 < characters.count {
      guard characters[index] == "-", characters[index + 1] == "-",
        index == 0
          || !(characters[index - 1].isLetter || characters[index - 1].isNumber || characters[index - 1] == "-")
      else {
        index += 1
        continue
      }
      var end = index + 2
      while end < characters.count, characters[end].isLowercase || characters[end].isNumber || characters[end] == "-" {
        end += 1
      }
      let name = String(characters[(index + 2)..<end])
      var short: String?
      if end + 2 < characters.count, characters[end] == "|", characters[end + 1] == "-",
        characters[end + 2] != "-", characters[end + 2].isLetter || characters[end + 2].isNumber
      {
        var shortEnd = end + 2
        while shortEnd < characters.count, characters[shortEnd].isLetter || characters[shortEnd].isNumber {
          shortEnd += 1
        }
        short = String(characters[(end + 2)..<shortEnd])
        end = shortEnd
      }
      let valued = end + 1 < characters.count && characters[end] == " " && characters[end + 1] == "<"
      if let first = name.first, first.isLetter, !flags.contains(where: { $0.name == name }) {
        flags.append(Flag(name: name, short: short, valued: valued))
      }
      index = end
    }
    return flags
  }

  /// The synopsis of `detail`: its first paragraph.
  public static func synopsis(of detail: String) -> String {
    let trimmed = detail.drop { $0 == "\n" }
    guard let range = trimmed.range(of: "\n\n") else {
      return String(trimmed)
    }
    return String(trimmed[..<range.lowerBound])
  }

  /// Returns the shorthand of each flag of `node`'s synopsis, by flag: its own, else the canonical one; a flag
  /// without one is left out.
  public static func shorts(of node: CommandTree.Node) -> [String: String] {
    var shorts: [String: String] = [:]
    for flag in flags(in: synopsis(of: node.detail)) where !handledEarlier.contains(flag.name) {
      if let short = flag.short ?? canonical[flag.name] {
        shorts[flag.name] = short
      }
    }
    return shorts
  }

  /// The flags of `node`'s synopsis without a shorthand, and the shorthands two of its flags share.
  public static func problems(of node: CommandTree.Node) -> [String] {
    var problems: [String] = []
    let named = flags(in: synopsis(of: node.detail)).filter { !handledEarlier.contains($0.name) }
    let shorts = Self.shorts(of: node)
    for flag in named where shorts[flag.name] == nil {
      problems.append("--\(flag.name) has no shorthand")
    }
    let byShort = Dictionary(grouping: shorts, by: \.value)
    for (short, flags) in byShort.sorted(by: { $0.key < $1.key }) where flags.count > 1 {
      problems.append("-\(short) stands for " + flags.map { "--\($0.key)" }.sorted().joined(separator: " and "))
    }
    return problems
  }

  /// Returns `arguments`, the options of `node`, with its shorthands turned into their flags, up to `--`; for a
  /// command handing the rest of its arguments on (`passThrough`, e.g. `herdr run <command...>`), up to its first
  /// positional too.
  public static func expand(_ arguments: [String], for node: CommandTree.Node) -> [String] {
    let shorts = Self.shorts(of: node)
    guard !shorts.isEmpty else {
      return arguments
    }
    let flags = Dictionary(shorts.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
    let valued = Set(Self.flags(in: synopsis(of: node.detail)).filter(\.valued).map(\.name))
    var result: [String] = []
    var ended = false
    var takesValue = false
    for argument in arguments {
      if ended {
        result.append(argument)
        continue
      }
      if takesValue {
        takesValue = false
        result.append(argument)
        continue
      }
      if argument == "--" || (node.passThrough && !argument.hasPrefix("-")) {
        ended = true
        result.append(argument)
        continue
      }
      var name: String?
      if argument.count >= 2, argument.hasPrefix("-"), !argument.hasPrefix("--") {
        name = flags[String(argument.dropFirst())]
      } else if argument.hasPrefix("--") {
        name = String(argument.dropFirst(2))
      }
      if let name, !name.contains("=") {
        takesValue = valued.contains(name)
      }
      if argument.count >= 2, argument.hasPrefix("-"), !argument.hasPrefix("--"),
        let flag = flags[String(argument.dropFirst())]
      {
        result.append("--\(flag)")
      } else {
        result.append(argument)
      }
    }
    return result
  }

  /// The problems of every command of `tree`, each after its command line, e.g. `nailgun space delete: --force has
  /// no shorthand`.
  public static func problems(_ tree: CommandTree, program: String) -> [String] {
    var found: [String] = []
    func visit(_ node: CommandTree.Node, path: [String]) {
      let path = path + [node.name]
      found += problems(of: node).map { "\(path.joined(separator: " ")): \($0)" }
      for child in node.children {
        visit(child, path: path)
      }
    }
    for node in tree.nodes {
      visit(node, path: [program])
    }
    return found
  }
}
