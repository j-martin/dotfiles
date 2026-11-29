import Foundation

/// What `git` would say about a repository, read from its `.git` files rather than by running `git`.
public enum GitRepository {
  /// Returns the git directory of the repository at `root`: its `.git` folder, or the one a worktree's or submodule's
  /// `.git` file points to with `gitdir: <path>`, relative to `root` unless absolute. `read` returns a file's content,
  /// nil for a folder or a missing file.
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

  /// Returns the branch checked out in the repository holding `path`, empty outside one or when detached.
  public static func branch(of path: String, exists: (String) -> Bool, read: (String) -> String?) -> String {
    guard let root = HerdrFinder.repoRoot(of: path, exists: exists),
      let head = read(gitDirectory(root: root, read: read) + "/HEAD")
    else {
      return ""
    }
    return branch(head: head)
  }
}
