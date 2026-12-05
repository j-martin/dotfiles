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

/// The branch of a new worktree: its type and ticket.
public struct BranchChoice: Equatable, Sendable {
  public var type: String
  public var ticket: String?

  /// Returns a choice.
  public init(type: String, ticket: String?) {
    self.type = type
    self.ticket = ticket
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
    let choices = try branchChoices(for: worktrees, in: space, givenType: type)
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
          let choice = choices[request.repo.name] ?? BranchChoice(type: "feat", ticket: space.ticket)
          let branch = branchName(in: space, repo: request.repo.name, choice: choice)
          let folder = WorktreeName.folder(
            repo: request.repo.name, ticket: choice.ticket, branch: branch, orgPrefix: orgPrefix, taken: taken)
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

  /// Adds the context `reference` (a URL, or a folder relative to `base`) to `space`'s `contexts`, with `note` when
  /// given (replacing the note of one already listed), under its lock, then syncs the `contexts/` links and
  /// `AGENTS.md`. A URL added again is no longer in `contexts_ignored`. Returns the space.
  @discardableResult
  public func addContext(
    _ reference: String, note: String?, to space: Space, base: String = FileManager.default.currentDirectoryPath
  ) throws -> Space {
    var context: SpaceContext
    if reference.contains("://") {
      context = SpaceContext(url: reference, note: note)
    } else {
      let path = SpaceStore.normalize(Paths.resolve(reference, base: base))
      var isFolder: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
        throw SpaceStore.Failure(description: "\(reference) is neither a URL nor a folder")
      }
      context = SpaceContext(path: Paths.abbreviate(path), note: note)
    }
    try SpaceLock.with(space: space.path) {
      let current = store.load(space.path)
      var contexts = current.config.contexts
      func same(_ other: SpaceContext) -> Bool {
        if let url = context.url {
          return other.url == url
        }
        return other.path.map { SpaceStore.normalize(Paths.resolve($0, base: space.path)) }
          == context.path.map { SpaceStore.normalize(Paths.expand($0)) }
      }
      if let index = contexts.firstIndex(where: same) {
        context.note = note ?? contexts[index].note
        contexts[index] = context
      } else {
        contexts.append(context)
      }
      var text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      text = SpaceYAML.replace(key: "contexts", with: SpaceYAML.value(of: contexts), in: text)
      let ignored = current.config.contextsIgnored.filter { $0 != context.url }
      if ignored != current.config.contextsIgnored {
        text = SpaceYAML.replace(key: "contexts_ignored", with: .list(ignored.map { .scalar($0) }), in: text)
      }
      try text.write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
    report("Added \(reference) to \(space.folder)")
    return try SpaceSync(settings: settings).syncLocal(space, store: store)
  }

  /// Appends the pull request at `url` to `space`'s `prs` with `state` (its state replaced when it is listed), under
  /// its lock, then regenerates `AGENTS.md`. Returns the space.
  @discardableResult
  public func addPullRequest(_ url: String, state: String, to space: Space) throws -> Space {
    try SpaceLock.with(space: space.path) {
      let current = store.load(space.path)
      var prs = current.config.prs
      if let index = prs.firstIndex(where: { $0.url == url }) {
        prs[index].state = state
      } else {
        prs.append(SpacePullRequest(url: url, state: state))
      }
      guard prs != current.config.prs else {
        return
      }
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      let edited = SpaceYAML.replace(key: "prs", with: SpaceYAML.value(of: prs), in: text)
      try edited.write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
    return try SpaceSync(settings: settings).syncLocal(space, store: store)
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

  /// Returns the branch name of a new worktree of `repo` in `space`: the ticket chosen, and as the title the space
  /// name's words for the folder's ticket, else the task's title.
  public func branchName(in space: Space, repo: String, choice: BranchChoice) -> String {
    let template = settings.branchTemplate(space: space.config, repo: repo)
    let folderTicket = SpaceName.ticket(in: SpaceName.undated(space.folder))
    let task = space.config.tasks.first { $0.key == choice.ticket }
    var title = SpaceName.undated(space.folder)
    if let folderTicket, title.hasPrefix(folderTicket) {
      title = String(title.dropFirst(folderTicket.count))
    }
    if choice.ticket != nil, choice.ticket != folderTicket, let taskTitle = task?.title {
      title = taskTitle
    } else if Slug.make(title).isEmpty {
      title = task?.title ?? space.config.tasks.first?.title ?? SpaceName.undated(space.folder)
    }
    return template.render(type: choice.type, ticket: choice.ticket, title: title)
  }

  /// Returns the branch of each worktree repo: the type `givenType`, else asked, and the ticket picked among the
  /// space's when it has several (the folder's preselected); asked once for every repo, or for each.
  public func branchChoices(for worktrees: [RepoRequest], in space: Space, givenType: String?) throws -> [String:
    BranchChoice]
  {
    guard !worktrees.isEmpty else {
      return [:]
    }
    let tickets = space.tickets
    let asksTicket = tickets.count > 1
    if let givenType, !asksTicket {
      let choice = BranchChoice(type: givenType, ticket: tickets.first)
      return Dictionary(worktrees.map { ($0.repo.name, choice) }, uniquingKeysWith: { first, _ in first })
    }
    let question = givenType == nil ? (asksTicket ? "branch type and ticket" : "branch type") : "ticket"
    let same = try worktrees.count == 1 || prompter.confirm("Same \(question) for every repo?", default: true)
    func ask(_ suffix: String) throws -> BranchChoice {
      let types = BranchTemplate.types
      let type = try givenType ?? types[prompter.pickOne("Branch type" + suffix, items: types, preselected: 0)]
      let ticket =
        try asksTicket ? tickets[prompter.pickOne("Ticket" + suffix, items: tickets, preselected: 0)] : tickets.first
      return BranchChoice(type: type, ticket: ticket)
    }
    if same {
      let choice = try ask("")
      return Dictionary(worktrees.map { ($0.repo.name, choice) }, uniquingKeysWith: { first, _ in first })
    }
    var result: [String: BranchChoice] = [:]
    for request in worktrees {
      result[request.repo.name] = try ask(" of \(request.repo.name)")
    }
    return result
  }
}
