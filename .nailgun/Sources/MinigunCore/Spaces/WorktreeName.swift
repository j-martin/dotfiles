import Foundation

/// Folder names of repos in a space.
public enum WorktreeName {
  /// Returns the folder of a worktree of `repo` (`<org>/<repo>`) on `branch`: `<repo>-<branch slug>`, e.g.
  /// `infra-feat-plt-1-fix` for `feat/PLT-1/fix`, prefixed with the org when `orgPrefix` (two repos of the space share
  /// a basename), numbered when taken.
  public static func folder(repo: String, branch: String, orgPrefix: Bool, taken: Set<String>) -> String {
    let parts = repo.split(separator: "/").map(String.init)
    let name = parts.last ?? repo
    let prefix = orgPrefix && parts.count > 1 ? parts[parts.count - 2] + "-" + name : name
    let slug = Slug.make(branch)
    let base = slug.isEmpty ? prefix : prefix + "-" + slug
    guard taken.contains(base) else {
      return base
    }
    var number = 2
    while taken.contains(base + "-\(number)") {
      number += 1
    }
    return base + "-\(number)"
  }

  /// Returns the folder of a symlinked repo: its basename, prefixed with the org when `orgPrefix`, numbered when taken.
  public static func symlink(repo: String, orgPrefix: Bool, taken: Set<String>) -> String {
    let parts = repo.split(separator: "/").map(String.init)
    let name = parts.last ?? repo
    let base = orgPrefix && parts.count > 1 ? parts[parts.count - 2] + "-" + name : name
    guard taken.contains(base) else {
      return base
    }
    var number = 2
    while taken.contains(base + "-\(number)") {
      number += 1
    }
    return base + "-\(number)"
  }
}
