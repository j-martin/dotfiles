import Foundation

/// What `git` would say about a repository, read from its `.git` files rather than by running `git`.
public enum GitRepository {
  /// Returns the git directory of the repository at `root`: its `.git` directory, or the one a worktree's or submodule's
  /// `.git` file points to with `gitdir: <path>`, relative to `root` unless absolute. `read` returns a file's content,
  /// nil for a directory or a missing file.
  public static func gitDirectory(root: String, read: (String) -> String?) -> String {
    let dotGit = root + "/.git"
    guard let content = read(dotGit), content.hasPrefix("gitdir:") else {
      return dotGit
    }
    let path = content.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
    return Paths.resolve(path, base: root)
  }

  /// Returns the branch checked out according to the content of `HEAD`, empty when it is detached, like
  /// `git branch --show-current`.
  public static func branch(head: String) -> String {
    let ref = head.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefix = "ref: refs/heads/"
    return ref.hasPrefix(prefix) ? String(ref.dropFirst(prefix.count)) : ""
  }

  /// What a repository storing its refs in a reftable (`extensions.refStorage = reftable`) keeps in its `HEAD` file.
  static let reftableHead = "ref: refs/heads/.invalid"

  /// Returns the branch checked out in the repository holding `path`, empty outside one or when detached; asks
  /// `reftable` with the repository's root when its `HEAD` file does not tell, its refs being in a reftable.
  public static func branch(
    of path: String, exists: (String) -> Bool, read: (String) -> String?, reftable: (String) -> String = { _ in "" }
  ) -> String {
    guard let root = root(of: path, exists: exists),
      let head = read(gitDirectory(root: root, read: read) + "/HEAD")
    else {
      return ""
    }
    guard head.trimmingCharacters(in: .whitespacesAndNewlines) != reftableHead else {
      return reftable(root)
    }
    return branch(head: head)
  }

  /// Returns the branch checked out in the repository at `root` from `git branch --show-current`, empty when it fails.
  public static func currentBranch(root: String) -> String {
    let output = try? Shell.run("git", ["-C", root, "branch", "--show-current"])
    return output.map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
  }

  /// Returns the closest directory holding `path`, or `path` itself, that has a `.git` entry, nil outside a repository.
  public static func root(of path: String, exists: (String) -> Bool) -> String? {
    var directory = path
    while directory.hasSuffix("/") {
      directory.removeLast()
    }
    while !directory.isEmpty {
      if exists(directory + "/.git") {
        return directory
      }
      guard let slash = directory.lastIndex(of: "/") else {
        break
      }
      directory = String(directory[..<slash])
    }
    return nil
  }
}
