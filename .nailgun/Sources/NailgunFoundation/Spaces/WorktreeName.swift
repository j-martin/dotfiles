import Foundation

/// Directory names of repositories in a space.
public enum WorktreeName {
  /// Returns the directory of a worktree of `repository` (`<org>/<repository>`) on `branch`, kept short: `<repository>-<ticket>`, e.g.
  /// `infra-plt-1` for `feat/PLT-1/fix-it`, a word of the branch added at a time while taken (`infra-plt-1-fix`),
  /// else `<repository>-<two words of the branch>` (`infra-fix-login` for `fix/login-redirect`, more words while taken);
  /// prefixed with the org when `orgPrefix` (two repositories of the space share a basename), numbered when still taken.
  public static func directory(repository: String, branch: String, orgPrefix: Bool, taken: Set<String>) -> String {
    let parts = repository.split(separator: "/").map(String.init)
    let name = parts.last ?? repository
    let prefix = orgPrefix && parts.count > 1 ? parts[parts.count - 2] + "-" + name : name
    let words = SpaceName.shortWords(branch, count: 6)
    let ticket = SpaceName.ticket(in: branch).map { [$0.lowercased()] } ?? []
    let least = ticket.isEmpty ? min(2, words.count) : 0
    let candidates = (least...max(least, words.count)).map { count in
      ([prefix] + ticket + words.prefix(count)).joined(separator: "-")
    }
    if let free = candidates.first(where: { !taken.contains($0) }) {
      return free
    }
    let base = candidates.last ?? prefix
    var number = 2
    while taken.contains(base + "-\(number)") {
      number += 1
    }
    return base + "-\(number)"
  }

  /// Returns the directory of a worktree on `branch` named after the branch alone, its `/` made `-` (`main`,
  /// `feat-login`), numbered when taken: for a repository named like its space.
  public static func directory(branch: String, taken: Set<String>) -> String {
    let base = branch.replacingOccurrences(of: "/", with: "-")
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
