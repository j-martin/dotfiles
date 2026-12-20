import Foundation

/// The worktree of a space a path is in.
public struct SpaceLocation: Equatable, Sendable {
  public var space: Space
  /// The worktree's directory in the space, e.g. `<space>/infra-feat-plt-1234-fix-login`.
  public var directory: String
  /// The main checkout.
  public var repository: LocalRepository
}

/// What `gnc` asks of a space: the branch name of a commit and a worktree for it.
public struct SpaceBranch {
  public var actions: SpaceActions

  /// Returns the helper.
  public init(actions: SpaceActions) {
    self.actions = actions
  }

  /// Returns the worktree of a space holding `path`, nil outside a space's worktrees.
  public func locate(_ path: String) -> SpaceLocation? {
    guard let match = actions.store.which(path, homeRoot: false).first else {
      return nil
    }
    let space = match.space
    let rest = match.path.dropFirst(space.path.count).split(separator: "/")
    guard let entry = rest.first.map(String.init), entry != "contexts" else {
      return nil
    }
    let directory = space.path + "/" + entry
    guard let checkout = SpaceGit.mainCheckout(ofWorktree: directory) else {
      return nil
    }
    return SpaceLocation(space: space, directory: directory, repository: Self.repository(at: checkout))
  }

  static func repository(at checkout: String) -> LocalRepository {
    return LocalRepository(path: checkout, name: checkout.split(separator: "/").suffix(2).joined(separator: "/"))
  }

  /// Returns the branch of a commit titled `title` in the space repository holding `path`, from the branch template with
  /// the type `givenType` (else asked) and the space's ticket (picked when it has several); nil outside a space or in
  /// one without a ticket.
  public func name(title: String, at path: String, givenType: String?) throws -> String? {
    guard let location = locate(path), !location.space.tickets.isEmpty else {
      return nil
    }
    let request = RepositoryRequest(repository: location.repository)
    let choices = try actions.branchChoices(for: [request], in: location.space, givenType: givenType)
    guard let choice = choices[location.repository.name] else {
      return nil
    }
    var words = title.trimmingCharacters(in: .whitespaces)
    if let key = SpaceName.ticket(in: words), words.hasPrefix(key) {
      words = String(words.dropFirst(key.count))
    }
    let template = actions.settings.branchTemplate(space: location.space.config, repository: location.repository.name)
    return template.render(type: choice.type, ticket: choice.ticket, title: words)
  }

  /// Adds a worktree of the space worktree holding `path`'s repository on the new `branch`, from `origin/HEAD` once fetched,
  /// and returns its directory.
  public func addWorktree(branch: String, at path: String) throws -> String {
    guard let location = locate(path) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) is not in a worktree of a space")
    }
    if let failure = SpaceGit.fetch([location.repository.path])[location.repository.path] {
      actions.report("Could not fetch \(location.repository.name), branching from what it has: \(failure)")
    }
    let space = location.space
    let basename = (location.repository.name as NSString).lastPathComponent
    let orgPrefix = space.config.repositories.contains {
      ($0.repository as NSString).lastPathComponent == basename
        && SpaceStore.normalize(Paths.expand($0.repository)) != location.repository.path
    }
    let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? [])
    let directory = WorktreeName.directory(
      repository: location.repository.name, branch: branch, orgPrefix: orgPrefix, taken: taken)
    try SpaceGit.addWorktree(repository: location.repository.path, path: space.path + "/" + directory, branch: branch)
    actions.report("Added \(directory) on \(branch)")
    _ = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
    return space.path + "/" + directory
  }
}
