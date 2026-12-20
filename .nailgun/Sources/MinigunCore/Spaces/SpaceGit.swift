import Foundation

/// The git commands the spaces run.
public enum SpaceGit {
  /// Runs `git` with `arguments` in `repository` and returns its trimmed output.
  @discardableResult
  public static func git(_ arguments: [String], in repository: String) throws -> String {
    let output = try Shell.run("git", ["-C", repository] + arguments)
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Returns why the clone at `path` is the only copy of some of its work, e.g. `no remote, uncommitted changes`: no
  /// remote, commits on no remote, uncommitted changes; nil when all of it is on a remote, or when git fails.
  public static func unsavedWork(ofClone path: String) -> String? {
    guard let remotes = try? git(["remote"], in: path),
      let status = try? git(["status", "--porcelain"], in: path)
    else {
      return nil
    }
    var reasons: [String] = []
    if remotes.isEmpty {
      reasons.append("no remote")
    } else if let count = (try? git(["rev-list", "--count", "--branches", "--not", "--remotes"], in: path)).flatMap(
      Int.init), count > 0
    {
      reasons.append("\(count) commit\(count == 1 ? "" : "s") on no remote")
    }
    if !status.isEmpty {
      reasons.append("uncommitted changes")
    }
    return reasons.isEmpty ? nil : reasons.joined(separator: ", ")
  }

  /// Returns whether `repository` has an `origin` remote.
  public static func hasOrigin(_ repository: String) -> Bool {
    return (try? git(["remote", "get-url", "origin"], in: repository)) != nil
  }

  /// Fetches `origin` in each of `repositories` that has one, in parallel, and returns the failures by repository.
  public static func fetch(_ repositories: [String]) -> [String: String] {
    let failures = Failures()
    DispatchQueue.concurrentPerform(iterations: repositories.count) { index in
      let repository = repositories[index]
      guard hasOrigin(repository) else {
        return
      }
      do {
        try git(["fetch", "--quiet", "origin"], in: repository)
      } catch {
        failures.add(repository, "\(error)")
      }
    }
    return failures.all
  }

  /// Returns the commit new branches start from: `origin/HEAD`, set from the remote when missing, else `HEAD` for a
  /// repository without `origin`.
  public static func base(of repository: String) throws -> String {
    guard hasOrigin(repository) else {
      return "HEAD"
    }
    if (try? git(["rev-parse", "--verify", "--quiet", "origin/HEAD"], in: repository)) == nil {
      try git(["remote", "set-head", "origin", "--auto"], in: repository)
    }
    return "origin/HEAD"
  }

  /// Returns whether `branch` exists locally in `repository`.
  public static func hasBranch(_ branch: String, in repository: String) -> Bool {
    return (try? git(["rev-parse", "--verify", "--quiet", "refs/heads/" + branch], in: repository)) != nil
  }

  /// Returns the local branch of `repository` that a new `branch` would clash with on a case-insensitive disk (macOS's): one
  /// whose name, or a directory of it, differs from `branch`'s only by case, e.g. `fix/PLT-1/a` for `fix/plt-1/b`; nil
  /// for none.
  public static func caseClash(_ branch: String, in repository: String) -> String? {
    return caseClash(branch, among: localBranches(in: repository))
  }

  /// Returns the local branches of `repository`, e.g. `feat/PLT-1/fix`.
  public static func localBranches(in repository: String) -> [String] {
    let output = (try? git(["for-each-ref", "--format=%(refname:short)", "refs/heads/"], in: repository)) ?? ""
    return output.split(separator: "\n").map(String.init)
  }

  /// Returns a name close to `branch` that git can create next to `branches`, `conflict` standing in its way: under a
  /// branch it is a directory of, the part below it joined with `-` (`feat/login-x` for `feat/login/x` next to
  /// `feat/login`), then `-2`, `-3`… until none conflicts.
  public static func freeRefName(_ branch: String, conflict: String, among branches: [String]) -> String {
    var base = branch
    if branch.hasPrefix(conflict + "/") {
      base = conflict + "-" + branch.dropFirst(conflict.count + 1).replacingOccurrences(of: "/", with: "-")
    }
    var candidate = base
    var number = 2
    while branches.contains(candidate) || refConflict(candidate, among: branches) != nil {
      candidate = "\(base)-\(number)"
      number += 1
    }
    return candidate
  }

  /// Returns the branch of `branches` that keeps git from creating `branch`: one it is a directory of, or that is a
  /// directory of it, e.g. `feat/login/allow-x` for `feat/login` (git's `cannot lock ref`), else one clashing by case
  /// (see `caseClash(_:among:)`); nil for none, `branch` itself included.
  public static func refConflict(_ branch: String, among branches: [String]) -> String? {
    let conflict = branches.first { existing in
      existing.hasPrefix(branch + "/") || branch.hasPrefix(existing + "/")
    }
    return conflict ?? caseClash(branch, among: branches)
  }

  /// Returns the branch of `branches` a new `branch` would clash with on a case-insensitive disk, see
  /// `caseClash(_:in:)`.
  static func caseClash(_ branch: String, among branches: [String]) -> String? {
    let parts = branch.split(separator: "/").map(String.init)
    return branches.first { existing in
      let other = existing.split(separator: "/").map(String.init)
      for (index, (mine, theirs)) in zip(parts, other).enumerated() {
        guard mine.lowercased() == theirs.lowercased() else {
          return false
        }
        let isName = index == parts.count - 1 || index == other.count - 1
        if mine != theirs {
          return true
        }
        if isName {
          return false
        }
      }
      return false
    }
  }

  /// Adds a worktree of `repository` at `path` on `branch`: the existing branch, else a new one from `base(of:)`.
  /// Returns whether `branch` is checked out in one of the worktrees of `repository`, its main checkout included.
  public static func isCheckedOut(_ branch: String, in repository: String) -> Bool {
    let worktrees = (try? git(["worktree", "list", "--porcelain"], in: repository)) ?? ""
    return worktrees.split(separator: "\n").contains { $0 == "branch refs/heads/\(branch)" }
  }

  /// Returns the worktree of `repository` (its main checkout included) where `branch` is checked out, nil when none is.
  public static func worktree(of branch: String, in repository: String) -> String? {
    let worktrees = (try? git(["worktree", "list", "--porcelain"], in: repository)) ?? ""
    return worktree(of: branch, porcelain: worktrees)
  }

  /// Returns the worktree a `git worktree list --porcelain` listing gives `branch`, nil when none.
  static func worktree(of branch: String, porcelain: String) -> String? {
    var path: String?
    for line in porcelain.split(separator: "\n") {
      if line.hasPrefix("worktree ") {
        path = String(line.dropFirst("worktree ".count))
      } else if line == "branch refs/heads/\(branch)" {
        return path
      }
    }
    return nil
  }

  /// Detaches the worktree at `path` from its branch, so another worktree can check it out; throws when it has
  /// uncommitted changes, which detaching would leave on a detached HEAD.
  public static func detach(worktree path: String) throws {
    guard try git(["status", "--porcelain"], in: path).isEmpty else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) has uncommitted changes: commit them first")
    }
    try git(["switch", "--detach"], in: path)
  }

  /// Returns `branch`, else the first of `branch-2`, `branch-3`… not checked out in a worktree of `repository`, so a second
  /// worktree of a repository gets its own branch; a branch only kept (e.g. by `msr`) is reused. The branches of `taken`,
  /// about to be checked out, count as checked out.
  public static func freeBranch(_ branch: String, in repository: String, taken: Set<String> = []) -> String {
    var candidate = branch
    var number = 2
    while taken.contains(candidate) || isCheckedOut(candidate, in: repository) {
      candidate = "\(branch)-\(number)"
      number += 1
    }
    return candidate
  }

  public static func addWorktree(repository: String, path: String, branch: String) throws {
    if hasBranch(branch, in: repository) {
      try git(["worktree", "add", "--quiet", path, branch], in: repository)
    } else {
      try git(["worktree", "add", "--quiet", "-b", branch, path, try base(of: repository)], in: repository)
    }
  }

  /// Returns the main checkout of the worktree at `path`, from its `.git` file: the repository's work tree, or the
  /// bare repository itself (e.g. `~/src/x.git`); nil when `path` is not a worktree.
  public static func mainCheckout(ofWorktree path: String) -> String? {
    guard let content = try? String(contentsOfFile: path + "/.git", encoding: .utf8), content.hasPrefix("gitdir:")
    else {
      return nil
    }
    let gitDirectory = GitRepository.gitDirectory(root: path) { try? String(contentsOfFile: $0, encoding: .utf8) }
    let range =
      gitDirectory.range(of: "/.git/worktrees/", options: .backwards)
      ?? gitDirectory.range(of: "/worktrees/", options: .backwards)
    return range.map { String(gitDirectory[..<$0.lowerBound]) }
  }

  /// Returns whether `path` is a repository of its own (a clone), its `.git` a directory rather than a worktree's file.
  public static func isClone(at path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path + "/.git", isDirectory: &directory) && directory.boolValue
  }

  /// Returns the branch checked out at `path`, nil when detached or not a repository.
  public static func branch(at path: String) -> String? {
    let branch = GitRepository.branch(
      of: path, exists: { FileManager.default.fileExists(atPath: $0) },
      read: { try? String(contentsOfFile: $0, encoding: .utf8) }, reftable: GitRepository.currentBranch(root:))
    return branch.isEmpty ? nil : branch
  }
}

/// Failures collected from concurrent work.
private final class Failures: @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: String] = [:]

  func add(_ key: String, _ message: String) {
    lock.lock()
    values[key] = message
    lock.unlock()
  }

  var all: [String: String] {
    lock.lock()
    defer { lock.unlock() }
    return values
  }
}
