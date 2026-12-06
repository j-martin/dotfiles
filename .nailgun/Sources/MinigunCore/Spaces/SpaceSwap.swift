import Foundation

/// `space swap`: turns a repo of a space from a worktree into a symlink to its main checkout (on the worktree's
/// branch), or back. The folder keeps its name both ways; the shells in it enter it again, and its idle agents are
/// restarted in it, as the folder they had is gone.
public struct SpaceSwap {
  public var actions: SpaceActions
  public var terminals: SpaceTerminals?

  /// Returns the swap helper, following the `terminals` in the swapped folder when given.
  public init(actions: SpaceActions, terminals: SpaceTerminals? = nil) {
    self.actions = actions
    self.terminals = terminals
  }

  private static let stashMessage = "minigun space swap"

  static func isDirty(_ path: String) -> Bool {
    return !((try? SpaceGit.git(["status", "--porcelain"], in: path)) ?? "").isEmpty
  }

  /// Returns the default branch of the repository at `checkout`: `origin/HEAD`'s, else `main` or `master`.
  static func defaultBranch(of checkout: String) -> String? {
    if let head = try? SpaceGit.git(["symbolic-ref", "--short", "refs/remotes/origin/HEAD"], in: checkout),
      head.hasPrefix("origin/")
    {
      return String(head.dropFirst("origin/".count))
    }
    return ["main", "master"].first { SpaceGit.hasBranch($0, in: checkout) }
  }

  /// Swaps the repo of `space` in the folder `path`. Returns the space once synced, nil when aborted.
  @discardableResult
  public func swap(_ space: Space, path: String) throws -> Space? {
    guard let repo = space.config.repos.first(where: { $0.path == path }) else {
      throw SpaceStore.Failure(description: "\(space.folder) has no repo in \(path)")
    }
    let running = (try? terminals?.terminals(of: space)) ?? []
    let swapped: Space?
    switch repo.kind {
    case .worktree:
      swapped = try toSymlink(space, repo)
    case .symlink:
      swapped = try toWorktree(space, repo)
    }
    if swapped != nil, let terminals {
      let folder = space.path + "/" + repo.path
      let inside = running.filter { $0.cwd == folder || $0.cwd.hasPrefix(folder + "/") }
      let swap = Concurrent.Shared((self, terminals))
      Concurrent.perform(inside.count) { index in
        swap.value.0.follow(inside[index], in: space, terminals: swap.value.1)
      }
    }
    return swapped
  }

  /// Sends a shell of the swapped folder into it again, restarts an idle agent there, and reports a busy one.
  private func follow(_ terminal: SpaceTerminal, in space: Space, terminals: SpaceTerminals) {
    do {
      if try !terminals.relocate(terminal, to: terminal.cwd) {
        actions.report("Restart \(terminal.label(in: space)): its folder was swapped")
      }
    } catch {
      actions.report("Could not follow \(terminal.address) into the swapped folder: \(error)")
    }
  }

  /// Removes the worktree, checks its branch out in the main checkout and links the folder to it.
  func toSymlink(_ space: Space, _ repo: SpaceRepo) throws -> Space? {
    let folder = space.path + "/" + repo.path
    guard let checkout = SpaceGit.mainCheckout(ofWorktree: folder), let branch = SpaceGit.branch(at: folder) else {
      throw SpaceStore.Failure(description: "\(repo.path) is not a worktree on a branch")
    }
    let prompter = actions.prompter
    var carry = false
    var force = false
    if Self.isDirty(folder) || Self.isDirty(checkout) {
      let choice = try prompter.pickOne(
        "\(repo.path) or \(Paths.abbreviate(checkout)) has uncommitted changes",
        items: [
          "Stash them: the worktree's move to the checkout, the checkout's stay in its stash",
          "Force: lose the worktree's changes", "Abort",
        ])
      switch choice {
      case 0: carry = true
      case 1: force = true
      default: return nil
      }
    }
    for other in actions.store.list() where other.path != space.path {
      for linked in other.config.repos
      where linked.kind == .symlink && SpaceStore.normalize(Paths.expand(linked.repo)) == checkout {
        let current = SpaceGit.branch(at: checkout) ?? "a detached HEAD"
        let choice = try prompter.pickOne(
          "\(other.folder) symlinks \(Paths.abbreviate(checkout)), now on \(current)",
          items: ["Swap it to a worktree first, keeping \(current)", "Leave it: it will be on \(branch)", "Abort"])
        if choice == 2 {
          return nil
        }
        if choice == 0, try toWorktree(other, linked) == nil {
          return nil
        }
      }
    }
    if carry {
      if Self.isDirty(checkout) {
        try SpaceGit.git(
          ["stash", "push", "--include-untracked", "--message", Self.stashMessage + " (checkout)"], in: checkout)
        actions.report("Stashed the changes of \(Paths.abbreviate(checkout)): `git stash list` there")
      }
      if Self.isDirty(folder) {
        try SpaceGit.git(["stash", "push", "--include-untracked", "--message", Self.stashMessage], in: folder)
      } else {
        carry = false
      }
    }
    actions.report("Swapping \(repo.path) to a symlink to \(Paths.abbreviate(checkout))…")
    try SpaceGit.git(["worktree", "remove"] + (force ? ["--force"] : []) + [folder], in: checkout)
    try SpaceGit.git(["checkout", "--quiet", branch], in: checkout)
    if carry {
      try SpaceGit.git(["stash", "pop", "--quiet"], in: checkout)
    }
    try FileManager.default.createSymbolicLink(atPath: folder, withDestinationPath: checkout)
    actions.report("\(repo.path) now links \(Paths.abbreviate(checkout)) on \(branch)")
    return try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
  }

  /// Moves the main checkout's branch into a worktree in the folder, carrying its uncommitted changes, and puts the
  /// checkout back on its default branch.
  func toWorktree(_ space: Space, _ repo: SpaceRepo) throws -> Space? {
    let folder = space.path + "/" + repo.path
    guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: folder) else {
      throw SpaceStore.Failure(description: "\(repo.path) is not a symlink")
    }
    let checkout = SpaceStore.normalize(Paths.resolve(destination, base: space.path))
    guard let branch = SpaceGit.branch(at: checkout) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(checkout)) is not on a branch")
    }
    guard let fallback = Self.defaultBranch(of: checkout), fallback != branch else {
      throw SpaceStore.Failure(
        description: "\(Paths.abbreviate(checkout)) is on its default branch \(branch): add a worktree with `space add`"
      )
    }
    actions.report("Swapping \(repo.path) to a worktree on \(branch)…")
    let carry = Self.isDirty(checkout)
    if carry {
      try SpaceGit.git(["stash", "push", "--include-untracked", "--message", Self.stashMessage], in: checkout)
    }
    try SpaceGit.git(["checkout", "--quiet", fallback], in: checkout)
    try FileManager.default.removeItem(atPath: folder)
    try SpaceGit.git(["worktree", "add", "--quiet", folder, branch], in: checkout)
    if carry {
      try SpaceGit.git(["stash", "pop", "--quiet"], in: folder)
    }
    actions.report("\(repo.path) is now a worktree on \(branch), \(Paths.abbreviate(checkout)) back on \(fallback)")
    return try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
  }
}
