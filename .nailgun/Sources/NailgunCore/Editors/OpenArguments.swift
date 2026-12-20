import Foundation

/// What `nailgun open` is asked to open.
public enum OpenArguments: Equatable, Sendable {
  /// A file or directory at its line and column, either possibly unknown, e.g. from Herdr's `jm-open-file` mod.
  case position(path: String, line: Int?, column: Int?)
  /// Files or directories, e.g. picked with fzf.
  case paths([String])
  /// The text read on stdin, written to a temporary file.
  case stdin

  /// Returns the Reminders deep-link URL when `target` is an `x-apple-reminderkit://` URL, a `reminder:<id>` URI,
  /// or a bare reminder UUID (as printed by `nailgun todo list`) that does not name an existing local file.
  public static func reminderURL(
    of target: String, fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
  ) -> URL? {
    let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    if lower.hasPrefix("x-apple-reminderkit://") {
      return URL(string: trimmed)
    }
    if lower.hasPrefix("reminder:") {
      let id = String(trimmed.dropFirst("reminder:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
      return id.isEmpty ? nil : URL(string: DotfilesTodo.url(id: id))
    }
    if UUID(uuidString: trimmed) != nil, !fileExists(trimmed) {
      return URL(string: DotfilesTodo.url(id: trimmed))
    }
    return nil
  }

  /// Returns the editor named by a leading `--editor <name>` of `arguments`, and the other arguments.
  public static func editorOption(_ arguments: [String]) -> (editor: String?, rest: [String]) {
    guard arguments.first == "--editor", arguments.count >= 2 else {
      return (nil, arguments)
    }
    return (arguments[1], Array(arguments.dropFirst(2)))
  }

  /// Returns what `arguments` asks: `-` for stdin, `<path> <line> [column]` when the line and column are numbers or
  /// empty, else every argument as a path; nil without a path.
  public static func parse(_ arguments: [String]) -> OpenArguments? {
    if arguments == ["-"] {
      return .stdin
    }
    guard let path = arguments.first, !path.isEmpty else {
      return nil
    }
    let numbers = arguments.dropFirst()
    if (1...2).contains(numbers.count), numbers.allSatisfy({ $0.isEmpty || Int($0) != nil }) {
      let line = Int(numbers.first ?? "")
      let column = numbers.count == 2 ? Int(numbers.last ?? "") : nil
      return .position(path: path, line: line, column: column)
    }
    return .paths(arguments)
  }
}
