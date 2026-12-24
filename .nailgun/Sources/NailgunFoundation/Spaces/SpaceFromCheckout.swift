import Foundation

/// A checkout on a branch a new space can take over: the branch moves to a worktree of the space and the checkout is
/// detached.
public struct SpaceCheckout: Equatable, Sendable {
  /// The checkout's directory: the clone's main checkout, or one of its worktrees.
  public var directory: String
  /// The clone the worktree is added to.
  public var repository: LocalRepository
  public var branch: String

  /// Returns a checkout.
  public init(directory: String, repository: LocalRepository, branch: String) {
    self.directory = directory
    self.repository = repository
    self.branch = branch
  }
}

/// `space create` from the repository and branch of a checkout (`--from`, `--from-checkout`, or asked in one).
public enum SpaceFromCheckout {
  /// Returns the checkout holding `path` when it is on a branch other than its repository's default one, nil otherwise.
  /// `clones` names its repository, else its last two directories do.
  public static func checkout(at path: String, clones: [LocalRepository]) -> SpaceCheckout? {
    let manager = FileManager.default
    guard
      let directory = GitRepository.root(of: SpaceStore.normalize(path), exists: { manager.fileExists(atPath: $0) }),
      let branch = SpaceGit.branch(at: directory)
    else {
      return nil
    }
    let main = SpaceGit.mainCheckout(ofWorktree: directory) ?? directory
    guard !isDefault(branch, defaultBranch: defaultBranch(of: main)) else {
      return nil
    }
    return SpaceCheckout(directory: directory, repository: repository(main: main, clones: clones), branch: branch)
  }

  /// Returns the repository of the checkout holding `path`, whatever its branch, nil outside one.
  /// `clones` names it, else its last two directories do.
  public static func repository(at path: String, clones: [LocalRepository]) -> LocalRepository? {
    let manager = FileManager.default
    guard
      let directory = GitRepository.root(of: SpaceStore.normalize(path), exists: { manager.fileExists(atPath: $0) })
    else {
      return nil
    }
    return repository(main: SpaceGit.mainCheckout(ofWorktree: directory) ?? directory, clones: clones)
  }

  private static func repository(main: String, clones: [LocalRepository]) -> LocalRepository {
    let name = main.split(separator: "/").suffix(2).joined(separator: "/")
    return clones.first { $0.path == main } ?? LocalRepository(path: main, name: name)
  }

  /// Returns the clones of `clones` whose main checkout is on a branch other than their default one.
  public static func candidates(_ clones: [LocalRepository]) -> [SpaceCheckout] {
    return clones.compactMap { clone in
      guard let branch = SpaceGit.branch(at: clone.path), !["main", "master"].contains(branch) else {
        return nil
      }
      return checkout(at: clone.path, clones: clones)
    }
  }

  /// Returns the default branch of `repository`, from `origin/HEAD`; nil without one.
  public static func defaultBranch(of repository: String) -> String? {
    guard
      let head = try? SpaceGit.git(["symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"], in: repository),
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

  /// Returns whether the checkout at `directory` has uncommitted changes, untracked files included.
  public static func isDirty(_ directory: String) throws -> Bool {
    return try !SpaceGit.git(["status", "--porcelain"], in: directory).isEmpty
  }
}

extension SpaceActions {
  /// Creates the space for `typed` (see `create(typed:date:repositories:type:)`) with `checkout`'s branch as a worktree, its
  /// checkout detached. Uncommitted changes there are asked about: moved to the worktree, or cancelled. Should it fail, the checkout gets its branch and changes back. Returns the space.
  public func create(
    typed: String, from checkout: SpaceCheckout, date: Date = Date(), type: String? = nil
  ) throws -> Space {
    let stashed = try SpaceFromCheckout.isDirty(checkout.directory)
    if stashed {
      let picked = try prompter.pickOne(
        "\(Paths.abbreviate(checkout.directory)) has uncommitted changes",
        items: ["Move them to the space's worktree", "Cancel"], preselected: 0)
      guard picked == 0 else {
        throw PromptCancelled("Cancelled: \(Paths.abbreviate(checkout.directory)) has uncommitted changes")
      }
    }
    if stashed {
      try SpaceGit.git(
        ["stash", "push", "--include-untracked", "--message", "space create: \(checkout.branch)"],
        in: checkout.directory)
    }
    try SpaceGit.git(["switch", "--quiet", "--detach"], in: checkout.directory)
    report("Detached \(Paths.abbreviate(checkout.directory)) from \(checkout.branch)")
    let request = RepositoryRequest(repository: checkout.repository, branch: checkout.branch)
    var space: Space
    do {
      space = try create(typed: typed, date: date, repositories: [request], type: type)
      if !SpaceGit.isCheckedOut(checkout.branch, in: checkout.repository.path) {
        space = try add(to: space, repositories: [request], type: type)
      }
    } catch {
      restore(checkout, stashed: stashed)
      throw error
    }
    if stashed {
      let worktree = space.config.repositories.first {
        SpaceGit.branch(at: space.path + "/" + $0.path) == checkout.branch
      }
      let directory = worktree.map { space.path + "/" + $0.path }
      do {
        guard let directory else {
          throw SpaceStore.Failure(description: "no worktree on \(checkout.branch)")
        }
        try SpaceGit.git(["stash", "pop", "--quiet"], in: directory)
        report("Moved the uncommitted changes to \(Paths.abbreviate(directory))")
      } catch {
        report("Could not apply the uncommitted changes, still in the stash of \(checkout.repository.name): \(error)")
      }
    }
    return space
  }

  /// Puts `checkout` back on its branch, unless a worktree has it, and its stashed changes back.
  private func restore(_ checkout: SpaceCheckout, stashed: Bool) {
    guard !SpaceGit.isCheckedOut(checkout.branch, in: checkout.repository.path) else {
      return
    }
    do {
      try SpaceGit.git(["switch", "--quiet", checkout.branch], in: checkout.directory)
      if stashed {
        try SpaceGit.git(["stash", "pop", "--quiet"], in: checkout.directory)
      }
      report("Put \(Paths.abbreviate(checkout.directory)) back on \(checkout.branch)")
    } catch {
      report("Could not put \(Paths.abbreviate(checkout.directory)) back on \(checkout.branch): \(error)")
    }
  }
}
