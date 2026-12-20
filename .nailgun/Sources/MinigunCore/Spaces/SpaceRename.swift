import Foundation

/// `space rename`: renames a space's `space.yaml` `name` and Herdr space, its directory kept so the IDEs and the rest
/// pointing at it keep working; with `directory`, renames its directory too, keeping its date, with its worktrees repaired,
/// its Claude Code sessions re-keyed and its terminals labeled with and moved to the new directory. Offered by sync, after
/// its ticket's title, for a space named only after its ticket or after none.
public struct SpaceRename {
  public var actions: SpaceActions
  public var terminals: SpaceTerminals
  /// Claude Code's sessions directory, one directory per working directory.
  public var claudeProjects: String

  /// Returns the rename helper.
  public init(
    actions: SpaceActions, terminals: SpaceTerminals, claudeProjects: String = Paths.expand("~/.claude/projects")
  ) {
    self.actions = actions
    self.terminals = terminals
    self.claudeProjects = claudeProjects
  }

  /// Returns the name of a task space inferred from its ticket and the ticket's title, e.g. `PLT-1234-fix-the-login`;
  /// nil for another space, or without a ticket or its title.
  public static func inferred(for space: Space) -> String? {
    guard space.kind == .task, let ticket = space.ticket,
      let title = space.config.tasks.first(where: { $0.key == ticket })?.title,
      !title.trimmingCharacters(in: .whitespaces).isEmpty
    else {
      return nil
    }
    return SpaceName.name(typed: ticket, title: title)
  }

  /// Returns the name sync offers for a task space named only after its ticket, e.g. `PLT-1234`, or after no ticket,
  /// e.g. `fix-login` made before its ticket was added: `inferred(for:)`, e.g. `PLT-1234-fix-the-login`; nil for a
  /// space named after its ticket and more, kept as named, or without a title.
  public static func proposal(for space: Space) -> String? {
    let current = space.displayName
    guard let name = inferred(for: space), name != current,
      current == space.ticket || SpaceName.ticket(in: current) == nil
    else {
      return nil
    }
    return name
  }

  /// Renames `space` after `typed` (see `SpaceName.name(typed:title:)`): its `name` and Herdr space, and with `directory`
  /// its directory too, keeping its date; its directory's name typed again still renames its `name` and Herdr space. Returns
  /// the renamed space, nil when aborted because an agent is busy in it.
  public func rename(_ space: Space, to typed: String, directory: Bool = false) throws -> Space? {
    guard let date = SpaceName.date(of: space.directory) else {
      throw SpaceStore.Failure(description: "\(space.directory) is undated: it keeps its name")
    }
    let name = SpaceName.name(typed: typed)
    guard !name.isEmpty else {
      throw SpaceStore.Failure(description: "A space needs a name")
    }
    let target = actions.store.root + "/" + date + "-" + name
    guard directory, target != space.path else {
      let herdr = terminals.herdrSpace(of: space)
      let renamed = space.config.name == name ? space : try actions.store.rename(space, to: name)
      renameHerdrSpace(herdr, to: renamed.displayName)
      if renamed.config.name != space.config.name {
        actions.report("Renamed \(space.displayName) to \(renamed.displayName), its directory kept")
      }
      return renamed
    }
    guard !FileManager.default.fileExists(atPath: target) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(target)) already exists")
    }
    let inside = try terminals.terminals(of: space)
    if let busy = inside.first(where: \.isBusy) {
      actions.report("Not renaming: \(busy.label(in: space)); wait for it, or stop it")
      return nil
    }
    let herdr = terminals.herdrSpace(of: space)
    try FileManager.default.moveItem(atPath: space.path, toPath: target)
    for repository in space.config.repositories {
      let directory = target + "/" + repository.path
      if FileManager.default.fileExists(atPath: directory) {
        try SpaceGit.git(["worktree", "repair"], in: directory)
      }
    }
    let move = SpaceMove(actions: actions, terminals: terminals, claudeProjects: claudeProjects)
    let directories = [space.path] + space.config.repositories.map { space.path + "/" + $0.path } + inside.map(\.cwd)
    for directory in Set(directories) where directory == space.path || directory.hasPrefix(space.path + "/") {
      move.rekeySessions(from: directory, to: target + directory.dropFirst(space.path.count))
    }
    let moved = try actions.store.rename(actions.store.load(target), to: name)
    let renamed = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(
      moved, store: actions.store)
    let following = Concurrent.Shared(move)
    Concurrent.perform(inside.count) { index in
      following.value.follow(inside[index], from: space, to: renamed, moved: [(space.path, target)])
    }
    renameHerdrSpace(herdr, to: renamed.displayName)
    actions.report("Renamed \(space.directory) to \(renamed.directory)")
    return renamed
  }

  /// Returns the name `space rename` offers for `space`: `inferred(for:)` from its ticket's title, else its name.
  public static func suggestion(for space: Space) -> String {
    return inferred(for: space) ?? space.displayName
  }

  /// Returns the name `renameAll` gives `space`: `proposal(for:)`, else its name, so a space named after its ticket and
  /// more keeps its name.
  static func renameAllName(for space: Space) -> String {
    return proposal(for: space) ?? space.displayName
  }

  /// Renames every dated space after `renameAllName(for:)`, its directories too with `directories`, so its `name` and Herdr
  /// space follow, reporting those that fail. Returns whether all were renamed.
  public func renameAll(directories: Bool = false) -> Bool {
    let spaces = actions.store.list().filter { SpaceName.date(of: $0.directory) != nil }
    let renaming = Concurrent.Shared(self)
    let renamed =
      (try? Concurrent.map(spaces, workers: Self.workers) { space -> Bool in
        do {
          return try renaming.value.rename(space, to: Self.renameAllName(for: space), directory: directories) != nil
        } catch {
          renaming.value.actions.report("Could not rename \(space.directory): \(error)")
          return false
        }
      }) ?? []
    return !renamed.contains(false)
  }

  /// Spaces `renameAll` renames at once.
  static let workers = 4

  private func renameHerdrSpace(_ id: String?, to name: String) {
    guard let id else {
      return
    }
    do {
      try terminals.renameHerdrSpace(id, to: name)
    } catch {
      actions.report("Rename its Herdr space to \(name): \(error)")
    }
  }
}
