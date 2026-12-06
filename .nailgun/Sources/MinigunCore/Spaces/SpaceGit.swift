import Foundation

/// The git commands the spaces run.
public enum SpaceGit {
  /// Runs `git` with `arguments` in `repo` and returns its trimmed output.
  @discardableResult
  public static func git(_ arguments: [String], in repo: String) throws -> String {
    let output = try Shell.run("git", ["-C", repo] + arguments)
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Returns whether `repo` has an `origin` remote.
  public static func hasOrigin(_ repo: String) -> Bool {
    return (try? git(["remote", "get-url", "origin"], in: repo)) != nil
  }

  /// Fetches `origin` in each of `repos` that has one, in parallel, and returns the failures by repo.
  public static func fetch(_ repos: [String]) -> [String: String] {
    let failures = Failures()
    DispatchQueue.concurrentPerform(iterations: repos.count) { index in
      let repo = repos[index]
      guard hasOrigin(repo) else {
        return
      }
      do {
        try git(["fetch", "--quiet", "origin"], in: repo)
      } catch {
        failures.add(repo, "\(error)")
      }
    }
    return failures.all
  }

  /// Returns the commit new branches start from: `origin/HEAD`, set from the remote when missing, else `HEAD` for a
  /// repository without `origin`.
  public static func base(of repo: String) throws -> String {
    guard hasOrigin(repo) else {
      return "HEAD"
    }
    if (try? git(["rev-parse", "--verify", "--quiet", "origin/HEAD"], in: repo)) == nil {
      try git(["remote", "set-head", "origin", "--auto"], in: repo)
    }
    return "origin/HEAD"
  }

  /// Returns whether `branch` exists locally in `repo`.
  public static func hasBranch(_ branch: String, in repo: String) -> Bool {
    return (try? git(["rev-parse", "--verify", "--quiet", "refs/heads/" + branch], in: repo)) != nil
  }

  /// Adds a worktree of `repo` at `path` on `branch`: the existing branch, else a new one from `base(of:)`.
  /// Returns whether `branch` is checked out in one of the worktrees of `repo`, its main checkout included.
  public static func isCheckedOut(_ branch: String, in repo: String) -> Bool {
    let worktrees = (try? git(["worktree", "list", "--porcelain"], in: repo)) ?? ""
    return worktrees.split(separator: "\n").contains { $0 == "branch refs/heads/\(branch)" }
  }

  /// Returns `branch`, else the first of `branch-2`, `branch-3`… not checked out in a worktree of `repo`, so a second
  /// worktree of a repo gets its own branch; a branch only kept (e.g. by `msr`) is reused.
  public static func freeBranch(_ branch: String, in repo: String) -> String {
    var candidate = branch
    var number = 2
    while isCheckedOut(candidate, in: repo) {
      candidate = "\(branch)-\(number)"
      number += 1
    }
    return candidate
  }

  public static func addWorktree(repo: String, path: String, branch: String) throws {
    if hasBranch(branch, in: repo) {
      try git(["worktree", "add", "--quiet", path, branch], in: repo)
    } else {
      try git(["worktree", "add", "--quiet", "-b", branch, path, try base(of: repo)], in: repo)
    }
  }

  /// Returns the main checkout of the worktree at `path`, from its `.git` file, nil when `path` is not a worktree.
  public static func mainCheckout(ofWorktree path: String) -> String? {
    guard let content = try? String(contentsOfFile: path + "/.git", encoding: .utf8), content.hasPrefix("gitdir:")
    else {
      return nil
    }
    let gitDirectory = GitRepository.gitDirectory(root: path) { try? String(contentsOfFile: $0, encoding: .utf8) }
    guard let range = gitDirectory.range(of: "/.git/worktrees/", options: .backwards) else {
      return nil
    }
    return String(gitDirectory[..<range.lowerBound])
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
