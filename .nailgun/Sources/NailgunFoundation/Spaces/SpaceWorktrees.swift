import Foundation

/// The worktrees `space cd` makes and removes in a space, the Worktrees tab's ⌃N and ⌃D.
public struct SpaceWorktrees {
  public var actions: SpaceActions

  /// Returns the helper.
  public init(actions: SpaceActions) {
    self.actions = actions
  }

  /// Where a new branch starts: the branch of the worktree it is made from, else `origin/HEAD`.
  public enum Base: Equatable, Sendable {
    case branch(String)
    case originHead
  }

  /// Returns the main checkout of the worktree `repository` of `space`.
  public static func checkout(of repository: SpaceRepository, in space: Space) -> String {
    return SpaceGit.mainCheckout(ofWorktree: space.path + "/" + repository.path) ?? Paths.expand(repository.repository)
  }

  /// Returns the branch the worktree `repository` of `space` is on, nil when detached.
  public static func branch(of repository: SpaceRepository, in space: Space) -> String? {
    return SpaceGit.branch(at: space.path + "/" + repository.path)
  }

  /// Returns the branch offered for a new worktree of `repository`: the branch template's for the space, made free.
  public func suggestedBranch(of repository: SpaceRepository, in space: Space) -> String {
    let name = repository.repository.split(separator: "/").suffix(2).joined(separator: "/")
    let templated = actions.branchName(
      in: space, repository: name, choice: BranchChoice(type: BranchTemplate.types[0], ticket: space.ticket))
    return SpaceGit.freeBranch(templated, in: Self.checkout(of: repository, in: space))
  }

  /// Adds a worktree of `repository`'s clone to `space` on the new `branch`, started from `base`; returns the space once
  /// synced.
  public func add(_ branch: String, from base: Base, of repository: SpaceRepository, in space: Space) throws -> Space {
    let checkout = Self.checkout(of: repository, in: space)
    guard !SpaceGit.hasBranch(branch, in: checkout) else {
      throw SpaceStore.Failure(description: "\(branch) already exists in \(Paths.abbreviate(checkout))")
    }
    let start: String
    switch base {
    case .branch(let name): start = name
    case .originHead: start = try SpaceGit.base(of: checkout)
    }
    let name = repository.repository.split(separator: "/").suffix(2).joined(separator: "/")
    let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? [])
    let directory =
      SpaceActions.isNamedLike(space, LocalRepository(path: checkout, name: name))
      ? WorktreeName.directory(branch: branch, taken: taken)
      : WorktreeName.directory(repository: name, branch: branch, orgPrefix: false, taken: taken)
    try SpaceGit.git(
      ["worktree", "add", "--quiet", "--no-track", "-b", branch, space.path + "/" + directory, start], in: checkout)
    actions.report("Added \(directory) on \(branch), from \(start)")
    return try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
  }

  /// Returns whether the worktree `repository` of `space` has uncommitted changes, untracked files included.
  public static func isDirty(_ repository: SpaceRepository, in space: Space) -> Bool {
    return (try? SpaceFromCheckout.isDirty(space.path + "/" + repository.path)) ?? false
  }

  /// Removes the worktree `repository` of `space`, keeping its branch, its changes lost when `force`; returns the space
  /// once synced.
  public func remove(_ repository: SpaceRepository, in space: Space, force: Bool) throws -> Space {
    let directory = space.path + "/" + repository.path
    try SpaceGit.git(
      ["worktree", "remove"] + (force ? ["--force"] : []) + [directory], in: Self.checkout(of: repository, in: space))
    actions.report("Removed \(repository.path)" + (repository.branch.map { ", keeping \($0)" } ?? ""))
    return try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
  }
}
