import Foundation

/// A repo to add to a space.
public struct RepoRequest: Equatable, Sendable {
  public var repo: LocalRepo
  public var kind: SpaceRepoKind

  /// Returns a request.
  public init(repo: LocalRepo, kind: SpaceRepoKind = .worktree) {
    self.repo = repo
    self.kind = kind
  }
}

/// `space create` and `space add`.
public struct SpaceActions {
  public var settings: SpacesSettings
  public var store: SpaceStore
  public var prompter: Prompter
  /// Reports progress to the user.
  public var report: (String) -> Void

  /// Returns the actions.
  public init(settings: SpacesSettings, prompter: Prompter, report: @escaping (String) -> Void) {
    self.settings = settings
    self.store = SpaceStore(root: settings.root)
    self.prompter = prompter
    self.report = report
  }

  /// The `space.yaml` of a new space, its ticket as its first task.
  public static func template(ticket: String?) -> String {
    var text = """
      ---
      # Space settings, every key optional: see `minigun space help`.
      # name: Herdr space name, the folder name without its date by default
      # branch: "{type}/{ticket}/{title}"

      """
    if let ticket {
      text += "tasks:\n  - \(ticket)\n"
    } else {
      text += "tasks: []\n"
    }
    text += "contexts: []\nrepos: []\nprs: []\n"
    return text
  }

  /// Creates the space for `typed` (a name or a ticket, e.g. `PLT-1234 fix login`) made on `date`, with `repos`. When
  /// a space already has the ticket, asks whether to use it instead. Returns the space.
  public func create(typed: String, date: Date = Date(), repos: [RepoRequest], type: String? = nil) throws -> Space {
    let name = SpaceName.name(typed: typed)
    guard !name.isEmpty else {
      throw SpaceStore.Failure(description: "A space needs a name or a ticket")
    }
    let ticket = SpaceName.ticket(in: name)
    if let ticket, let existing = try existingSpace(for: ticket) {
      return existing
    }
    let path = store.root + "/" + SpaceName.folder(name: name, date: date)
    guard !FileManager.default.fileExists(atPath: path) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) already exists")
    }
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    try Self.template(ticket: ticket).write(toFile: path + "/" + Space.configFile, atomically: true, encoding: .utf8)
    report("Created \(Paths.abbreviate(path))")
    return try add(to: store.load(path), repos: repos, type: type)
  }

  private func existingSpace(for ticket: String) throws -> Space? {
    let matches = store.list().filter { $0.ticket == ticket }
    let archived = store.list(archived: true).filter { $0.ticket == ticket }
    for space in archived {
      report("\(ticket) also has the archived space \(space.folder)")
    }
    guard !matches.isEmpty else {
      return nil
    }
    let items = matches.map { "Open \($0.folder)" } + ["Create a new space anyway"]
    let picked = try prompter.pickOne("\(ticket) already has a space", items: items, preselected: 0)
    return picked < matches.count ? matches[picked] : nil
  }

  /// Adds `repos` to `space`: worktrees on new branches named from the branch template, or symlinks. Returns the space
  /// once synced.
  public func add(to space: Space, repos: [RepoRequest], type: String? = nil) throws -> Space {
    let worktrees = repos.filter { $0.kind == .worktree }
    let fetchFailures = SpaceGit.fetch(worktrees.map(\.repo.path))
    for (repo, message) in fetchFailures.sorted(by: { $0.key < $1.key }) {
      report("Could not fetch \(Paths.abbreviate(repo)), branching from what it has: \(message)")
    }
    let types = try branchTypes(for: worktrees, given: type)
    var taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? []))
    let basenames =
      space.config.repos.map { ($0.repo as NSString).lastPathComponent }
      + repos.map(\.repo.name).map {
        ($0 as NSString).lastPathComponent
      }
    let clashing = Set(basenames.filter { name in basenames.filter { $0 == name }.count > 1 })
    var failures: [String] = []
    for request in repos {
      let basename = (request.repo.name as NSString).lastPathComponent
      let orgPrefix = clashing.contains(basename)
      do {
        switch request.kind {
        case .symlink:
          let folder = WorktreeName.symlink(repo: request.repo.name, orgPrefix: orgPrefix, taken: taken)
          try FileManager.default.createSymbolicLink(
            atPath: space.path + "/" + folder, withDestinationPath: request.repo.path)
          taken.insert(folder)
          report("Linked \(folder) -> \(Paths.abbreviate(request.repo.path))")
        case .worktree:
          let branch = branchName(in: space, repo: request.repo.name, type: types[request.repo.name] ?? "feat")
          let folder = WorktreeName.folder(
            repo: request.repo.name, ticket: space.ticket, branch: branch, orgPrefix: orgPrefix, taken: taken)
          try SpaceGit.addWorktree(repo: request.repo.path, path: space.path + "/" + folder, branch: branch)
          taken.insert(folder)
          report("Added \(folder) on \(branch)")
        }
      } catch {
        failures.append("\(request.repo.name): \(error)")
      }
    }
    let synced = try SpaceSync(settings: settings).syncLocal(space, store: store)
    guard failures.isEmpty else {
      throw SpaceStore.Failure(description: "Could not add every repo:\n" + failures.joined(separator: "\n"))
    }
    return synced
  }

  /// Adds `groups` to the space's `groups` in `space.yaml`, under its lock, so `space add` offers their remaining repos
  /// first.
  public func record(groups: [String], in space: Space) throws {
    guard !groups.isEmpty else {
      return
    }
    try SpaceLock.with(space: space.path) {
      let current = store.load(space.path)
      let all = current.config.groups + groups.filter { !current.config.groups.contains($0) }
      guard all != current.config.groups else {
        return
      }
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      let edited = SpaceYAML.replace(key: "groups", with: .list(all.map { .scalar($0) }), in: text)
      try edited.write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
  }

  /// Returns the branch name of a new worktree of `repo` in `space`: its ticket and its name's words as the title.
  public func branchName(in space: Space, repo: String, type: String) -> String {
    let template = settings.branchTemplate(space: space.config, repo: repo)
    let ticket = space.ticket
    var title = SpaceName.undated(space.folder)
    if let ticket, title.hasPrefix(ticket) {
      title = String(title.dropFirst(ticket.count))
    }
    if Slug.make(title).isEmpty {
      title = space.config.tasks.first?.title ?? SpaceName.undated(space.folder)
    }
    return template.render(type: type, ticket: ticket, title: title)
  }

  /// Returns the branch type of each worktree repo: `given`, else asked once for all of them or for each.
  private func branchTypes(for worktrees: [RepoRequest], given: String?) throws -> [String: String] {
    guard !worktrees.isEmpty else {
      return [:]
    }
    if let given {
      return Dictionary(worktrees.map { ($0.repo.name, given) }, uniquingKeysWith: { first, _ in first })
    }
    let types = BranchTemplate.types
    let same = try worktrees.count == 1 || prompter.confirm("Same branch type for every repo?", default: true)
    if same {
      let type = types[try prompter.pickOne("Branch type", items: types, preselected: 0)]
      return Dictionary(worktrees.map { ($0.repo.name, type) }, uniquingKeysWith: { first, _ in first })
    }
    var result: [String: String] = [:]
    for request in worktrees {
      result[request.repo.name] = types[try prompter.pickOne("Branch type of \(request.repo.name)", items: types)]
    }
    return result
  }
}
