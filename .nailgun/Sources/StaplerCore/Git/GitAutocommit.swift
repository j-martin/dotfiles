import Foundation

/// The paths `git sync` commits by itself, listed in `.git-sync-autocommit` at the top of the work tree, e.g. files apps
/// rewrite: one pathspec a line (e.g. `dir/*.md`), blank lines and `#` comments ignored, a line starting with `!`
/// excluding a path from the others (e.g. `!dir/notes.md`). Their new files are added even when ignored.
public struct GitAutocommit: Equatable {
  /// The pathspecs committed, each from the top of the work tree.
  public var paths: [String]
  /// The pathspecs excluded from them.
  public var excluded: [String]

  /// The name of the list at the top of the work tree.
  public static let fileName = ".git-sync-autocommit"

  /// Returns the pathspecs of the list `text`.
  public static func parse(_ text: String) -> GitAutocommit {
    var list = GitAutocommit(paths: [], excluded: [])
    for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
      if line.isEmpty || line.hasPrefix("#") {
        continue
      }
      if line.hasPrefix("!") {
        list.excluded.append(":(top,exclude)\(line.dropFirst())")
      } else {
        list.paths.append(":(top)\(line)")
      }
    }
    return list
  }

  /// Returns `pathspec` as the list names it, e.g. `dir/*.md`.
  public static func name(_ pathspec: String) -> String {
    return pathspec.replacingOccurrences(of: ":(top)", with: "")
  }
}
