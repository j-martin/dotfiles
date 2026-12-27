import Foundation
import Yams

/// The `--output json|yaml` (`-o`) option every command printing JSON takes, `--json` standing for `--output json`: read once
/// where a command line comes in (`extract`), it becomes `--json` for the command, which prints through `print(json:)`.
public enum OutputFormat: String, Sendable {
  case json, yaml

  /// Reads `json` or `yaml`, or their first letter, `j` or `y`.
  public init?(named name: String) {
    switch name {
    case "json", "j": self = .json
    case "yaml", "y": self = .yaml
    default: return nil
    }
  }

  /// The format of this run, JSON unless `--output yaml` came in.
  nonisolated(unsafe) public static var current: OutputFormat = .json

  /// The option, for the usage texts.
  public static let option = "--output|-o json|yaml|j|y"

  /// Removes `--output <format>` (`json`, `yaml`, or `j`, `y`; `--output=<format>`, or `-o <format>` when a format follows, `-o` alone being
  /// another command's flag, e.g. `space changes --open`) from `arguments`, sets `current`, and puts `--json` in its
  /// place so the command prints JSON; throws on a format other than `json` or `yaml`.
  public static func extract(_ arguments: [String]) throws -> [String] {
    var arguments = arguments
    var value: String?
    let end = arguments.firstIndex(of: "--") ?? arguments.endIndex
    if let index = arguments[..<end].firstIndex(of: "--output") {
      guard index + 1 < end else {
        throw Failure(description: "--output needs json or yaml")
      }
      value = arguments[index + 1]
      arguments.removeSubrange(index...(index + 1))
    } else if let index = arguments[..<end].firstIndex(where: { $0.hasPrefix("--output=") }) {
      value = String(arguments[index].dropFirst("--output=".count))
      arguments.remove(at: index)
    } else if let index = arguments[..<end].firstIndex(of: "-o"), index + 1 < end,
      OutputFormat(named: arguments[index + 1]) != nil
    {
      value = arguments[index + 1]
      arguments.removeSubrange(index...(index + 1))
    }
    guard let value else {
      return arguments
    }
    guard let format = OutputFormat(named: value) else {
      throw Failure(description: "Unknown output \(value): json (j) or yaml (y)")
    }
    current = format
    if !arguments.contains("--json") {
      arguments.insert("--json", at: arguments.firstIndex(of: "--") ?? arguments.endIndex)
    }
    return arguments
  }

  /// Returns `arguments` through `extract`, exiting with status 2 and the error on a wrong format: where a command
  /// line comes in.
  public static func extractOrExit(_ arguments: [String]) -> [String] {
    do {
      return try extract(arguments)
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      exit(2)
    }
  }

  /// Prints `json`, a JSON document or JSON lines, in the `current` format.
  public static func print(json: String) {
    Swift.print(current == .yaml ? (try? yaml(fromJSON: json)) ?? json : json)
  }

  /// Prints `data`, JSON, in the `current` format.
  public static func print(json data: Data) {
    print(json: String(decoding: data, as: UTF8.self))
  }

  /// Returns `json` as YAML, its keys sorted, each line of JSON lines a document of its own.
  public static func yaml(fromJSON json: String) throws -> String {
    if let document = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) {
      return try trimmed(Yams.serialize(node: node(document)))
    }
    let lines = json.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    let documents = try lines.map { line in
      try trimmed(
        Yams.serialize(node: node(JSONSerialization.jsonObject(with: Data(line.utf8), options: [.fragmentsAllowed]))))
    }
    return documents.joined(separator: "\n---\n")
  }

  private static func trimmed(_ text: String) -> String {
    return text.hasSuffix("\n") ? String(text.dropLast()) : text
  }

  /// The YAML node of a value of `JSONSerialization`, its strings quoted when they would read as another type.
  private static func node(_ value: Any) -> Node {
    switch value {
    case let dictionary as [String: Any]:
      return Node(dictionary.keys.sorted().map { (Node($0), node(dictionary[$0] ?? NSNull())) })
    case let array as [Any]:
      return Node(array.map(node))
    case let number as NSNumber where isBool(number):
      return Node(number.boolValue ? "true" : "false", Tag(.bool))
    case let number as NSNumber:
      return Node(number.stringValue, Tag(.float))
    case let string as String:
      if string.contains("\n") {
        return Node(string, Tag(.str), .literal)
      }
      let plain = Resolver.default.resolveTag(of: Node(string)) == .str
      return Node(string, Tag(.str), plain ? .any : .doubleQuoted)
    default:
      return Node("null", Tag(.null))
    }
  }

  private static func isBool(_ number: NSNumber) -> Bool {
    #if canImport(Darwin)
      return CFGetTypeID(number) == CFBooleanGetTypeID()
    #else
      return String(cString: number.objCType) == "c"
    #endif
  }

  /// A wrong `--output`.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }
}
