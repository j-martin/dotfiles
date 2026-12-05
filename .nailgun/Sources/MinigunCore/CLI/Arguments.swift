import Foundation

/// Command line arguments: positionals, `--flag`s and repeatable `--option value`s.
public struct Arguments {
  public private(set) var positionals: [String] = []
  private var options: [String: [String]] = [:]
  private var flags: Set<String> = []

  /// Thrown for an unknown option or one missing its value.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// Parses `arguments`, `valued` naming the options that take a value; `--` ends the options.
  public init(_ arguments: [String], valued: Set<String>) throws {
    var index = 0
    var onlyPositionals = false
    while index < arguments.count {
      let argument = arguments[index]
      index += 1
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
