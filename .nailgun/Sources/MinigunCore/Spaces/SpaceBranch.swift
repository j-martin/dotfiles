import Foundation

/// The repo of a space a path is in.
public struct SpaceLocation: Equatable, Sendable {
  public var space: Space
  /// The repo's folder in the space, e.g. `<space>/infra-PLT-1234`.
  public var folder: String
  /// The main checkout.
  public var repo: LocalRepo
  public var kind: SpaceRepoKind
}

/// What `gnc` asks of a space: the branch name of a commit and a worktree for it.
public struct SpaceBranch {
  public var actions: SpaceActions

  /// Returns the helper.
  public init(actions: SpaceActions) {
    self.actions = actions
  }

  /// Returns the repo of a space holding `path`, nil outside a space's repos.
  public func locate(_ path: String) -> SpaceLocation? {
    guard let match = actions.store.which(path, homeRoot: false).first else {
      return nil
    }
    let space = match.space
    let rest = match.path.dropFirst(space.path.count).split(separator: "/")
    guard let entry = rest.first.map(String.init), entry != "contexts" else {
      return nil
    }
    let folder = space.path + "/" + entry
    if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: folder) {
      let checkout = SpaceStore.normalize(Paths.resolve(destination, base: space.path))
      return SpaceLocation(space: space, folder: folder, repo: Self.repo(at: checkout), kind: .symlink)
    }
    guard let checkout = SpaceGit.mainCheckout(ofWorktree: folder) else {
      return nil
    }
    return SpaceLocation(space: space, folder: folder, repo: Self.repo(at: checkout), kind: .worktree)
  }

  static func repo(at checkout: String) -> LocalRepo {
    return LocalRepo(path: checkout, name: checkout.split(separator: "/").suffix(2).joined(separator: "/"))
  }

  /// Returns the branch of a commit titled `title` in the space repo holding `path`, from the branch template with
  /// the type `givenType` (else asked) and the space's ticket (picked when it has several); nil outside a space or in
  /// one without a ticket.
  public func name(title: String, at path: String, givenType: String?) throws -> String? {
    guard let location = locate(path), !location.space.tickets.isEmpty else {
      return nil
    }
    let request = RepoRequest(repo: location.repo, kind: .worktree)
    let choices = try actions.branchChoices(for: [request], in: location.space, givenType: givenType)
    guard let choice = choices[location.repo.name] else {
      return nil
    }
    var words = title.trimmingCharacters(in: .whitespaces)
    if let key = SpaceName.ticket(in: words), words.hasPrefix(key) {
      words = String(words.dropFirst(key.count))
    }
    let template = actions.settings.branchTemplate(space: location.space.config, repo: location.repo.name)
    return template.render(type: choice.type, ticket: choice.ticket, title: words)
  }

  /// Adds a worktree of the space worktree holding `path`'s repo on the new `branch`, from `origin/HEAD` once fetched,
  /// and returns its folder.
  public func addWorktree(branch: String, at path: String) throws -> String {
    guard let location = locate(path), location.kind == .worktree else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) is not in a worktree of a space")
    }
    if let failure = SpaceGit.fetch([location.repo.path])[location.repo.path] {
      actions.report("Could not fetch \(location.repo.name), branching from what it has: \(failure)")
    }
    let space = location.space
    let basename = (location.repo.name as NSString).lastPathComponent
    let orgPrefix = space.config.repos.contains {
      ($0.repo as NSString).lastPathComponent == basename
        && SpaceStore.normalize(Paths.expand($0.repo)) != location.repo.path
    }
    let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? [])
    let template = actions.settings.branchTemplate(space: space.config, repo: location.repo.name)
    let folder = WorktreeName.folder(
      repo: location.repo.name, ticket: template.ticket(in: branch), branch: branch, orgPrefix: orgPrefix, taken: taken)
    try SpaceGit.addWorktree(repo: location.repo.path, path: space.path + "/" + folder, branch: branch)
    actions.report("Added \(folder) on \(branch)")
    _ = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(space, store: actions.store)
    return space.path + "/" + folder
  }
}
