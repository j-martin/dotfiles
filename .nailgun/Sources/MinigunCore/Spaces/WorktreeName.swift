import Foundation

/// Folder names of repos in a space.
public enum WorktreeName {
  /// Returns the folder of a worktree of `repo` (`<org>/<repo>`) on `branch`, kept short: `<repo>-<ticket>`, e.g.
  /// `infra-plt-1` for `feat/PLT-1/fix-it`, a word of the branch added at a time while taken (`infra-plt-1-fix`),
  /// else `<repo>-<two words of the branch>` (`infra-fix-login` for `fix/login-redirect`, more words while taken);
  /// prefixed with the org when `orgPrefix` (two repos of the space share a basename), numbered when still taken.
  public static func folder(repo: String, branch: String, orgPrefix: Bool, taken: Set<String>) -> String {
    let parts = repo.split(separator: "/").map(String.init)
    let name = parts.last ?? repo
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
}
