import Foundation

/// Command line arguments: positionals, `--flag`s (some with a short form, e.g. `-a` for `--all`) and repeatable
/// `--option value`s.
public struct Arguments {
  public private(set) var positionals: [String] = []
  private var options: [String: [String]] = [:]
  private var flags: Set<String> = []

  /// Thrown for an unknown option or one missing its value.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// The short and former names of options, e.g. `--repo` for `--repository` and `--folder` for `--directory`, read as
  /// their full names.
  public static let shortNames = [
    "repo": "repository", "no-repos": "no-repositories", "folder": "directory", "folders": "directories",
  ]

  /// Parses `arguments`, `valued` naming the options that take a value and `short` the flags a letter stands for, e.g.
  /// `-a` for `--all` (another `-x` stays a positional); `--` ends the options, and the `shortNames` of options are
  /// read as their full names.
  public init(_ arguments: [String], valued: Set<String>, short: [Character: String] = [:]) throws {
    var index = 0
    var onlyPositionals = false
    while index < arguments.count {
      let argument = arguments[index]
      index += 1
      if !onlyPositionals, argument.count == 2, argument.first == "-", let letter = argument.last,
        let flag = short[letter]
      {
        flags.insert(flag)
        continue
      }
      guard !onlyPositionals, argument.hasPrefix("--") else {
        positionals.append(argument)
        continue
      }
      if argument == "--" {
        onlyPositionals = true
        continue
      }
      var name = String(argument.dropFirst(2))
      var inline: String?
      if let equals = name.firstIndex(of: "=") {
        inline = String(name[name.index(after: equals)...])
        name = String(name[..<equals])
      }
      name = Self.shortNames[name] ?? name
      if valued.contains(name) {
        if let inline {
          options[name, default: []].append(inline)
        } else {
          guard index < arguments.count else {
            throw Failure(description: "--\(name) needs a value")
          }
          options[name, default: []].append(arguments[index])
          index += 1
        }
      } else {
        flags.insert(name)
      }
    }
  }

  /// Returns every value of `--<name>`.
  public func values(_ name: String) -> [String] {
    return options[name] ?? []
  }

  /// Returns the last value of `--<name>`.
  public func value(_ name: String) -> String? {
    return options[name]?.last
  }

  /// Returns whether `--<name>` was given.
  public func flag(_ name: String) -> Bool {
    return flags.contains(name)
  }
}
