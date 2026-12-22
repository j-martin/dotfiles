import Foundation

/// The pure parts of `nailgun open --find`, the file picker of the `e` alias.
public enum OpenFinder {
  /// The most files the All tab lists, e.g. under `~`, where every file is far too many.
  public static let allLimit = 100_000

  /// Returns the path `query` names when it is one of an existing file, `exists` telling, e.g. a path copied from a
  /// diff without its `a/` or `b/` prefix; nil to pick among the files.
  public static func directPath(_ query: String, exists: (String) -> Bool) -> String? {
    var path = query.trimmingCharacters(in: .whitespaces)
    for prefix in ["a/", "b/"] where path.hasPrefix(prefix) && !exists(path) {
      path = String(path.dropFirst(prefix.count))
    }
    return !path.isEmpty && exists(path) ? path : nil
  }

  /// Returns the path `query` names when it looks like one, a single word with a `/` or a `.`, of a file not there:
  /// neither `listed` nor at the end of a path listed, which the picker finds; nil otherwise, to pick among the files.
  public static func newPath(_ query: String, listed: [String]) -> String? {
    let path = query.trimmingCharacters(in: .whitespaces)
    guard !path.isEmpty, !path.contains(where: \.isWhitespace), path.contains("/") || path.contains("."),
      !path.hasSuffix("/")
    else {
      return nil
    }
    let named = listed.contains { $0 == path || $0.hasSuffix("/" + path) }
    return named ? nil : path
  }

  /// Returns the lines of a file listing `output`, sorted, the empty ones left out, at most `limit` of them.
  public static func files(_ output: String, limit: Int = .max) -> [String] {
    return Array(output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted().prefix(limit))
  }

  /// Returns the title of the All tab listing `count` files, saying when they are cut at `allLimit`.
  public static func allTitle(count: Int) -> String {
    return count >= allLimit ? "All (first \(allLimit))" : "All"
  }
}
