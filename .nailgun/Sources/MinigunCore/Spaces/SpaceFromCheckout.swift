import Foundation

/// A checkout on a branch a new space can take over: the branch moves to a worktree of the space and the checkout is
/// detached.
public struct SpaceCheckout: Equatable, Sendable {
  /// The checkout's folder: the clone's main checkout, or one of its worktrees.
  public var folder: String
  /// The clone the worktree is added to.
  public var repo: LocalRepo
  public var branch: String

  /// Returns a checkout.
  public init(folder: String, repo: LocalRepo, branch: String) {
    self.folder = folder
    self.repo = repo
    self.branch = branch
  }
}

/// `space create` from the repo and branch of a checkout (`--from`, `--from-checkout`, or asked in one).
public enum SpaceFromCheckout {
  /// What to do with the uncommitted changes of the checkout.
  public enum Changes: Equatable, Sendable {
    /// Stash them, then apply them in the new worktree.
    case move
    /// Leave the checkout on its branch and link it in the space instead.
    case link
  }

  /// Returns the checkout holding `path` when it is on a branch other than its repo's default one, nil otherwise.
  /// `clones` names its repo, else its last two folders do.
  public static func checkout(at path: String, clones: [LocalRepo]) -> SpaceCheckout? {
    let manager = FileManager.default
    guard let folder = GitRepository.root(of: SpaceStore.normalize(path), exists: { manager.fileExists(atPath: $0) }),
      let branch = SpaceGit.branch(at: folder)
    else {
      return nil
    }
    let main = SpaceGit.mainCheckout(ofWorktree: folder) ?? folder
    guard !isDefault(branch, defaultBranch: defaultBranch(of: main)) else {
      return nil
    }
    let name = main.split(separator: "/").suffix(2).joined(separator: "/")
    let repo = clones.first { $0.path == main } ?? LocalRepo(path: main, name: name)
    return SpaceCheckout(folder: folder, repo: repo, branch: branch)
  }

  /// Returns the clones of `clones` whose main checkout is on a branch other than their default one.
  public static func candidates(_ clones: [LocalRepo]) -> [SpaceCheckout] {
    return clones.compactMap { clone in
      guard let branch = SpaceGit.branch(at: clone.path), !["main", "master"].contains(branch) else {
        return nil
      }
      return checkout(at: clone.path, clones: clones)
    }
  }

  /// Returns the default branch of `repo`, from `origin/HEAD`; nil without one.
  public static func defaultBranch(of repo: String) -> String? {
    guard let head = try? SpaceGit.git(["symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"], in: repo),
      head.hasPrefix("origin/")
    else {
      return nil
    }
    return String(head.dropFirst("origin/".count))
  }

  /// Returns whether `branch` is the default one: `defaultBranch` when known, else `main` or `master`.
  public static func isDefault(_ branch: String, defaultBranch: String?) -> Bool {
    if let defaultBranch {
      return branch == defaultBranch
    }
    return branch == "main" || branch == "master"
  }

  /// Returns the space name offered for `branch`: its parts without a leading branch type, words split on `-` and
  /// `_`, a ticket upper-cased, e.g. `PLT-12 fix login` for `feat/plt-12/fix-login`.
  public static func suggestedName(branch: String) -> String {
    var parts = branch.split(separator: "/").map(String.init)
    if parts.count > 1, BranchTemplate.types.contains(parts[0]) {
      parts.removeFirst()
    }
    return parts.map { part in
      if part.wholeMatch(of: /[A-Za-z][A-Za-z0-9]+-[0-9]+/) != nil {
        return part.uppercased()
      }
      return part.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }.joined(separator: " ")
  }

  /// Returns whether the checkout at `folder` has uncommitted changes, untracked files included.
  public static func isDirty(_ folder: String) throws -> Bool {
    return try !SpaceGit.git(["status", "--porcelain"], in: folder).isEmpty
  }
}

extension SpaceActions {
  /// Creates the space for `typed` (see `create(typed:date:repos:type:)`) with `checkout`'s branch as a worktree, its
  /// checkout detached. Uncommitted changes there are asked about: moved to the worktree, the repo linked instead, or
  /// cancelled. Should it fail, the checkout gets its branch and changes back. Returns the space.
  public func create(
    typed: String, from checkout: SpaceCheckout, date: Date = Date(), type: String? = nil
  ) throws -> Space {
    var changes: SpaceFromCheckout.Changes?
    if try SpaceFromCheckout.isDirty(checkout.folder) {
      let items = [
        "Move them to the space's worktree", "Link \(Paths.abbreviate(checkout.folder)) instead, on \(checkout.branch)",
        "Cancel",
      ]
      let picked = try prompter.pickOne(
        "\(Paths.abbreviate(checkout.folder)) has uncommitted changes", items: items, preselected: 0)
      guard picked < 2 else {
        throw PromptCancelled("Cancelled: \(Paths.abbreviate(checkout.folder)) has uncommitted changes")
      }
      changes = picked == 0 ? .move : .link
    }
    if changes == .link {
      let link = RepoRequest(
        repo: LocalRepo(path: checkout.folder, name: checkout.repo.name), kind: .symlink)
      return try create(typed: typed, date: date, repos: [link], type: type)
    }
    let stashed = changes == .move
    if stashed {
      try SpaceGit.git(
        ["stash", "push", "--include-untracked", "--message", "space create: \(checkout.branch)"], in: checkout.folder)
    }
    try SpaceGit.git(["switch", "--quiet", "--detach"], in: checkout.folder)
    report("Detached \(Paths.abbreviate(checkout.folder)) from \(checkout.branch)")
    let request = RepoRequest(repo: checkout.repo, kind: .worktree, branch: checkout.branch)
    var space: Space
    do {
      space = try create(typed: typed, date: date, repos: [request], type: type)
      if !SpaceGit.isCheckedOut(checkout.branch, in: checkout.repo.path) {
        space = try add(to: space, repos: [request], type: type)
      }
    } catch {
      restore(checkout, stashed: stashed)
      throw error
    }
    if stashed {
      let worktree = space.config.repos.first { SpaceGit.branch(at: space.path + "/" + $0.path) == checkout.branch }
      let folder = worktree.map { space.path + "/" + $0.path }
      do {
        guard let folder else {
          throw SpaceStore.Failure(description: "no worktree on \(checkout.branch)")
        }
        try SpaceGit.git(["stash", "pop", "--quiet"], in: folder)
        report("Moved the uncommitted changes to \(Paths.abbreviate(folder))")
      } catch {
        report("Could not apply the uncommitted changes, still in the stash of \(checkout.repo.name): \(error)")
      }
    }
    return space
  }

  /// Puts `checkout` back on its branch, unless a worktree has it, and its stashed changes back.
  private func restore(_ checkout: SpaceCheckout, stashed: Bool) {
    guard !SpaceGit.isCheckedOut(checkout.branch, in: checkout.repo.path) else {
      return
    }
    do {
      try SpaceGit.git(["switch", "--quiet", checkout.branch], in: checkout.folder)
      if stashed {
        try SpaceGit.git(["stash", "pop", "--quiet"], in: checkout.folder)
      }
      report("Put \(Paths.abbreviate(checkout.folder)) back on \(checkout.branch)")
    } catch {
      report("Could not put \(Paths.abbreviate(checkout.folder)) back on \(checkout.branch): \(error)")
    }
  }
}
