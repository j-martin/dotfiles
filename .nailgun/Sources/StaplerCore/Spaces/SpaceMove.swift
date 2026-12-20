import Foundation

/// `space move`: moves worktrees of a space to another space with `git worktree move`, with their tickets and PRs,
/// their Claude Code sessions re-keyed to the new paths, and their terminals labeled with the target, so jm-space moves
/// their tabs there.
public struct SpaceMove {
  public var actions: SpaceActions
  public var terminals: SpaceTerminals
  /// Claude Code's sessions directory, one directory per working directory.
  public var claudeProjects: String

  /// Returns the move helper.
  public init(
    actions: SpaceActions, terminals: SpaceTerminals, claudeProjects: String = Paths.expand("~/.claude/projects")
  ) {
    self.actions = actions
    self.terminals = terminals
    self.claudeProjects = claudeProjects
  }

  /// Returns Claude Code's session directory name of `path`: every character but letters and digits as `-`.
  public static func claudeProjectName(_ path: String) -> String {
    return String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
  }

  /// Moves the repositories of `source` in the directories `paths` to `target`. Returns the target once synced, nil when
  /// aborted because an agent is busy in a moved directory.
  @discardableResult
  public func move(_ paths: [String], from source: Space, to target: Space) throws -> Space? {
    guard source.path != target.path else {
      throw SpaceStore.Failure(description: "\(source.directory) is already where they are")
    }
    let repositories = source.config.repositories.filter { paths.contains($0.path) }
    let directories = repositories.map { source.path + "/" + $0.path }
    let inside = try terminals.terminals(of: source).filter { terminal in
      directories.contains { terminal.cwd == $0 || terminal.cwd.hasPrefix($0 + "/") }
    }
    if let busy = inside.first(where: \.isBusy) {
      actions.report("Not moving: \(busy.label(in: source)); wait for it, or stop it")
      return nil
    }
    var taken = Set((try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? [])
    var moved: [(from: String, to: String)] = []
    for repository in repositories {
      let from = source.path + "/" + repository.path
      var name = repository.path
      var number = 2
      while taken.contains(name) {
        name = repository.path + "-\(number)"
        number += 1
      }
      let to = target.path + "/" + name
      actions.report("Moving \(repository.path) to \(target.directory)…")
      try FileManager.default.createDirectory(
        atPath: (to as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      if SpaceGit.isClone(at: from) {
        try FileManager.default.moveItem(atPath: from, toPath: to)
      } else {
        let checkout = SpaceGit.mainCheckout(ofWorktree: from) ?? Paths.expand(repository.repository)
        try SpaceGit.git(["worktree", "move", from, to], in: checkout)
      }
      taken.insert(name)
      moved.append((from, to))
      rekeySessions(from: from, to: to)
      actions.report("Moved \(repository.path) to \(target.directory)" + (name == repository.path ? "" : " as \(name)"))
    }
    let move = Concurrent.Shared((self, moved))
    Concurrent.perform(inside.count) { index in
      move.value.0.follow(inside[index], from: source, to: target, moved: move.value.1)
    }
    let sync = SpaceSync(settings: actions.settings, report: actions.report)
    try sync.syncLocal(source, store: actions.store)
    let tickets = repositories.compactMap(\.ticket)
    try actions.record(tasks: tickets, in: target)
    let names = repositories.compactMap { SpaceNetworkSync.gitHubRepository(at: Paths.expand($0.repository)) }
    for pr in source.config.prs where names.contains(where: { pr.url.contains("github.com/\($0)/pull/") }) {
      try actions.addPullRequest(pr.url, state: pr.state ?? "open", to: target)
    }
    return try sync.syncLocal(actions.store.load(target.path), store: actions.store)
  }

  /// Labels a terminal of a moved directory with the target space, and sends a shell to the directory's new place; an idle
  /// agent with a known session is restarted there, a busy one is reported to restart.
  func follow(_ terminal: SpaceTerminal, from source: Space, to target: Space, moved: [(from: String, to: String)]) {
    do {
      try terminals.label(terminal, space: target)
      guard let place = moved.first(where: { terminal.cwd == $0.from || terminal.cwd.hasPrefix($0.from + "/") }) else {
        return
      }
      let directory = place.to + terminal.cwd.dropFirst(place.from.count)
      guard try terminals.relocate(terminal, to: directory) else {
        actions.report("Restart \(terminal.label(in: source)): its directory moved to \(Paths.abbreviate(place.to))")
        return
      }
      if !terminal.agent.isEmpty {
        actions.report("Restarted \(terminal.label(in: source)) in \(Paths.abbreviate(directory))")
      }
    } catch {
      actions.report("Could not move \(terminal.address) along: \(error)")
    }
  }

  /// Renames the Claude Code session directory of `from` to that of `to`, merging into one already there.
  func rekeySessions(from: String, to: String) {
    let manager = FileManager.default
    let old = claudeProjects + "/" + Self.claudeProjectName(from)
    let new = claudeProjects + "/" + Self.claudeProjectName(to)
    guard manager.fileExists(atPath: old) else {
      return
    }
    do {
      if !manager.fileExists(atPath: new) {
        try manager.moveItem(atPath: old, toPath: new)
        return
      }
      for name in try manager.contentsOfDirectory(atPath: old) where !manager.fileExists(atPath: new + "/" + name) {
        try manager.moveItem(atPath: old + "/" + name, toPath: new + "/" + name)
      }
    } catch {
      actions.report("Could not move the Claude sessions of \(Paths.abbreviate(from)): \(error)")
    }
  }
}
