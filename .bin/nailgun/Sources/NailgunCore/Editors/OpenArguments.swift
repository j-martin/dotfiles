/// What `nailgun open` is asked to open.
public enum OpenArguments: Equatable, Sendable {
  /// A file or folder at its line and column, either possibly unknown, e.g. from Herdr's `jm-open-file` mod.
  case position(path: String, line: Int?, column: Int?)
  /// Files or folders, e.g. picked with fzf.
  case paths([String])
  /// The text read on stdin, written to a temporary file.
  case stdin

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
