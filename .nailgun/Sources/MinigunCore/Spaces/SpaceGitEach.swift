import Foundation

/// A git command run in every repo of a space, what `space git` does at a space folder that is not itself a repo.
public struct SpaceGitEach {
  /// A repo the command runs in: its folder in the space and its path.
  public struct Target: Equatable {
    public var name: String
    public var path: String
  }

  public var space: Space

  /// Returns the command of `space`.
  public init(space: Space) {
    self.space = space
  }

  /// The repos the command runs in, in `space.yaml`'s order: those whose folder exists.
  public var targets: [Target] {
    return space.config.repos.compactMap { repo in
      let path = space.path + "/" + repo.path
      var isFolder: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
        return nil
      }
      return Target(name: repo.path, path: path)
    }
  }

  /// The warning printed before running `arguments` in `count` repos.
  public func warning(_ arguments: [String], count: Int) -> String {
    let command = (["git"] + arguments).map(Self.shellWord).joined(separator: " ")
    return "warning: not in a repo, running `\(command)` in the \(count) repos of the space \(space.displayName)"
  }

  private static func shellWord(_ text: String) -> String {
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:@%+,"))
    if !text.isEmpty, text.unicodeScalars.allSatisfy(plain.contains) {
      return text
    }
    return Shell.quote(text)
  }

  /// Returns the environment each repo's git runs with: `LESS` (when set: git sets its own `FRX` otherwise) gains `-F`
  /// and `-X`, so each repo's pager quits when its output fits and leaves it on screen under its header, instead of
  /// clearing it.
  public static func environment(less: String?) -> [String: String] {
    guard let less, !less.isEmpty else {
      return [:]
    }
    return ["LESS": less + " -F -X"]
  }

  /// The line heading the output of the repo `target`.
  public static func header(_ target: Target, color: Bool) -> String {
    let text = "==> \(target.name)"
    return color ? "\u{1B}[1;34m\(text)\u{1B}[0m" : text
  }
}
