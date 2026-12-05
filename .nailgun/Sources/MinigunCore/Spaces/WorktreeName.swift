import Foundation

/// Folder names of repos in a space.
public enum WorktreeName {
  /// Returns the folder of a worktree of `repo` (`<org>/<repo>`): `<repo>-<ticket>`, or `<repo>-<branch slug>` without
  /// a ticket, prefixed with the org when `orgPrefix` (two repos of the space share a basename). When taken, the slug of
  /// the branch's last part is added, then a number.
  public static func folder(repo: String, ticket: String?, branch: String, orgPrefix: Bool, taken: Set<String>)
    -> String
  {
    let parts = repo.split(separator: "/").map(String.init)
    let name = parts.last ?? repo
    let prefix = orgPrefix && parts.count > 1 ? parts[parts.count - 2] + "-" + name : name
    let branchSlug = Slug.make(branch)
    let titleSlug = Slug.make(branch.split(separator: "/").last.map(String.init) ?? branch)
    var candidates: [String] = []
    if let ticket, !ticket.isEmpty {
      candidates.append(prefix + "-" + ticket)
      if !titleSlug.isEmpty, titleSlug != Slug.make(ticket) {
        candidates.append(prefix + "-" + ticket + "-" + titleSlug)
      }
    } else {
      candidates.append(prefix + "-" + branchSlug)
    }
    if let free = candidates.first(where: { !taken.contains($0) }) {
      return free
    }
    let base = candidates.last!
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
