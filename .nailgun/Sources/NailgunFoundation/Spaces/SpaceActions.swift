import Foundation

/// A repository to add to a space.
public struct RepositoryRequest: Equatable, Sendable {
  public var repository: LocalRepository
  /// The existing branch a worktree checks out, instead of a new one named from the branch template.
  public var branch: String?

  /// Returns a request.
  public init(repository: LocalRepository, branch: String? = nil) {
    self.repository = repository
    self.branch = branch
  }
}

/// The branch of a new worktree: its type and ticket.
public struct BranchChoice: Equatable, Sendable {
  public var type: String
  public var ticket: String?
  /// The ticket's title when known from its tracker, e.g. an epic's child picked for the branch.
  public var title: String?
  /// Checks out the repository's default branch (`origin/HEAD`) instead of a new branch.
  public var defaultBranch: Bool

  /// Returns a choice.
  public init(type: String, ticket: String?, title: String? = nil, defaultBranch: Bool = false) {
    self.type = type
    self.ticket = ticket
    self.title = title
    self.defaultBranch = defaultBranch
  }
}

/// `space create` and `space add`.
public struct SpaceActions {
  public var settings: SpacesSettings
  public var store: SpaceStore
  public var prompter: Prompter
  /// Reports progress to the user.
  public var report: (String) -> Void
  /// The trackers' part: the ticket's title for a new space, epics' children, In Progress and assignment; nil leaves
  /// the trackers alone.
  public var tracking: SpaceTransitions?

  /// Returns the actions.
  public init(
    settings: SpacesSettings, prompter: Prompter, report: @escaping (String) -> Void, tracking: SpaceTransitions? = nil
  ) {
    self.settings = settings
    self.store = SpaceStore(root: settings.root)
    self.prompter = prompter
    self.report = report
    self.tracking = tracking
  }

  /// The `space.yaml` of a new space, its ticket as its first task, `subtype` following `type` when given.
  public static func template(ticket: String?, type: SpaceType = .work, subtype: SpaceSubtype? = nil) -> String {
    var text = """
      ---
      # Space settings, every key optional: see `nailgun-core space help`.
      # name: Herdr space name, the directory name without its date by default
      # branch: "{type}/{ticket}/{title}"
      # type: work (the default) or ephemeral, with subtype: review or scratch

      type: \(type.rawValue)

      """
    if let subtype {
      text += "subtype: \(subtype.rawValue)\n"
    }
    if let ticket {
      text += "tasks:\n  - \(ticket)\n"
    } else {
      text += "tasks: []\n"
    }
    text += "contexts: []\nrepositories: []\nprs: []\n"
    return text
  }

  /// Creates the space for `typed` (a name, a ticket or its URL, e.g. `PLT-1234 fix login`) made on `date`, with
  /// `repositories`. When a space already has the ticket, asks whether to use it instead, and a scratch space of the
  /// same directory is reused. Returns the space.
  public func create(typed: String, date: Date = Date(), repositories: [RepositoryRequest], type: String? = nil) throws
    -> Space
  {
    let typed = SpaceName.typed(typed)
    guard !SpaceName.name(typed: typed).isEmpty else {
      throw SpaceStore.Failure(description: "A space needs a name or a ticket")
    }
    let ticket = SpaceName.ticket(in: SpaceName.name(typed: typed))
    if let ticket, let existing = try existingSpace(for: ticket) {
      return existing
    }
    let name = SpaceName.name(typed: typed, title: try ticketTitle(typed: typed, ticket: ticket))
    let path = store.root + "/" + SpaceName.directory(name: name, date: date)
    guard !FileManager.default.fileExists(atPath: path) else {
      if Space(path: path).ephemeralType?.subtype == .scratch, let scratch = try? store.loadChecked(path) {
        report("Reusing \(Paths.abbreviate(path))")
        return scratch
      }
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) already exists")
    }
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    let ephemeral = Space(path: path).ephemeralType
    try Self.template(ticket: ticket, type: ephemeral?.type ?? .work, subtype: ephemeral?.subtype).write(
      toFile: path + "/" + Space.configFile, atomically: true, encoding: .utf8)
    report("Created \(Paths.abbreviate(path))")
    return try add(to: store.load(path), repositories: repositories, type: type)
  }

  /// Returns the URL of `ticket` in its tracker (see `SpaceTransitions.link`), `ticket` itself without trackers.
  public func link(_ ticket: String) -> String {
    return tracking?.link(ticket) ?? ticket
  }

  /// Returns the title of a space typed as a bare ticket, fetched from its tracker and editable; nil when more was
  /// typed, without trackers, or when the tracker cannot tell.
  private func ticketTitle(typed: String, ticket: String?) throws -> String? {
    let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let tracking, let ticket, trimmed.hasPrefix(ticket),
      Slug.make(String(trimmed.dropFirst(ticket.count))).isEmpty
    else {
      return nil
    }
    do {
      report("Fetching \(tracking.link(ticket))…")
      let task = try tracking.trackers.tracker(nil).task(ticket)
      do {
        return try prompter.text("Title of \(ticket)", initial: task.title)
      } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
        return task.title
      }
    } catch let cancelled as PromptCancelled {
      throw cancelled
    } catch {
      report("Could not fetch \(tracking.link(ticket)): \(error)")
      return nil
    }
  }

  private func existingSpace(for ticket: String) throws -> Space? {
    let matches = store.list().filter { $0.ticket == ticket }
    let archived = store.list(archived: true).filter { $0.ticket == ticket }
    guard !matches.isEmpty || !archived.isEmpty else {
      return nil
    }
    let items =
      matches.map { "Open \($0.directory)" } + archived.map { "Restore the archived \($0.directory)" }
      + ["Create a new space anyway"]
    let picked = try prompter.pickOne("\(ticket) already has a space", items: items, preselected: 0)
    if picked < matches.count {
      return matches[picked]
    }
    if picked < matches.count + archived.count {
      return try SpaceRemoval(actions: self, terminals: HerdrTerminals()).restore(archived[picked - matches.count])
    }
    return nil
  }

  /// Adds `repositories` to `space` as worktrees, on new branches named from the branch template unless a request names its
  /// branch. Returns the space once synced.
  public func add(to space: Space, repositories: [RepositoryRequest], type: String? = nil) throws -> Space {
    if !repositories.isEmpty {
      report("Fetching \(repositories.map(\.repository.name).joined(separator: ", "))…")
    }
    let fetchFailures = SpaceGit.fetch(repositories.map(\.repository.path))
    for (repository, message) in fetchFailures.sorted(by: { $0.key < $1.key }) {
      report("Could not fetch \(Paths.abbreviate(repository)), branching from what it has: \(message)")
    }
    let named = repositories.filter { $0.branch == nil }
    let choices = try pickChildren(of: try branchChoices(for: named, in: space, givenType: type), in: space)
    var taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? []))
    let names = Set(
      space.config.repositories.map { $0.repository.split(separator: "/").suffix(2).joined(separator: "/") }
        + repositories.map(\.repository.name))
    let basenames = names.map { ($0 as NSString).lastPathComponent }
    let clashing = Set(basenames.filter { name in basenames.filter { $0 == name }.count > 1 })
    var failures: [String] = []
    var planned: [(repository: String, directory: String, branch: String)] = []
    var branches: [String: Set<String>] = [:]
    for request in repositories {
      let basename = (request.repository.name as NSString).lastPathComponent
      let orgPrefix = clashing.contains(basename)
      if let branch = request.branch {
        let directory = worktreeDirectory(
          request.repository, branch: branch, in: space, orgPrefix: orgPrefix, taken: taken)
        taken.insert(directory)
        branches[request.repository.path, default: []].insert(branch)
        planned.append((request.repository.path, directory, branch))
        continue
      }
      let choice = choices[request.repository.name] ?? BranchChoice(type: "feat", ticket: space.ticket)
      let branchWanted =
        choice.defaultBranch
        ? Self.defaultBranch(of: request.repository)
        : branchName(in: space, repository: request.repository.name, choice: choice)
      let creating = branches[request.repository.path] ?? []
      guard let wanted = try takeOver(branchWanted, repository: request.repository, into: space, planned: creating)
      else {
        failures.append("\(request.repository.name): skipped, \(branchWanted) is checked out elsewhere")
        continue
      }
      guard
        let branch = try resolveRefConflict(
          wanted, repository: request.repository, planned: branches[request.repository.path] ?? [])
      else {
        failures.append("\(request.repository.name): skipped, \(wanted) cannot be created")
        continue
      }
      let directory = worktreeDirectory(
        request.repository, branch: branch, in: space, orgPrefix: orgPrefix, taken: taken)
      taken.insert(directory)
      branches[request.repository.path, default: []].insert(branch)
      planned.append((request.repository.path, directory, branch))
    }
    failures += addWorktrees(planned, in: space)
    report("Updating \(space.directory)…")
    let synced = try SpaceSync(settings: settings, report: report).syncLocal(space, store: store)
    let branchTickets = named.compactMap { choices[$0.repository.name]?.ticket }
    startProgress(on: branchTickets.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, in: synced)
    guard failures.isEmpty else {
      throw SpaceStore.Failure(description: "Could not add every repo:\n" + failures.joined(separator: "\n"))
    }
    return synced
  }

  /// Returns the directory of the worktree of `repository` on `branch` in `space`: the branch alone when the repository
  /// is named like the space (see `WorktreeName.directory(branch:taken:)`), else `WorktreeName.directory`.
  private func worktreeDirectory(
    _ repository: LocalRepository, branch: String, in space: Space, orgPrefix: Bool, taken: Set<String>
  ) -> String {
    if Self.isNamedLike(space, repository) {
      return WorktreeName.directory(branch: branch, taken: taken)
    }
    return WorktreeName.directory(repository: repository.name, branch: branch, orgPrefix: orgPrefix, taken: taken)
  }

  /// Returns whether `repository`'s basename is the name of `space`, its directory without its date.
  static func isNamedLike(_ space: Space, _ repository: LocalRepository) -> Bool {
    return (repository.name as NSString).lastPathComponent == SpaceName.undated(space.directory)
  }

  /// Returns the default branch of `repository` (`origin/HEAD`), else `main`.
  static func defaultBranch(of repository: LocalRepository) -> String {
    return SpaceFromCheckout.defaultBranch(of: repository.path) ?? "main"
  }

  /// Returns the branch to check out in `repository` for `branch` in `space`: itself when free; when a worktree outside the
  /// space has it checked out, asks to take it over (first: that worktree detached, the branch checked out in the
  /// space), use a free `branch-2`, or skip the repository (nil). A second worktree of the space, or no terminal to ask
  /// (e.g. an agent's `space create`), gets the free name. `planned` are the branches about to be created in it.
  func takeOver(_ branch: String, repository: LocalRepository, into space: Space, planned: Set<String>) throws
    -> String?
  {
    let free = SpaceGit.freeBranch(branch, in: repository.path, taken: planned)
    guard free != branch, !planned.contains(branch), let holder = SpaceGit.worktree(of: branch, in: repository.path),
      !SpaceStore.normalize(holder).hasPrefix(SpaceStore.normalize(space.path) + "/")
    else {
      return free
    }
    let items = [
      "Take it over: detach \(Paths.abbreviate(holder)) and check \(branch) out here", "Use \(free)",
      "Skip \(repository.name)",
    ]
    let picked: Int
    do {
      picked = try prompter.pickOne(
        "\(repository.name): \(branch) is checked out in \(Paths.abbreviate(holder))", items: items, preselected: 0)
    } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
      return free
    }
    switch picked {
    case 0:
      try SpaceGit.detach(worktree: holder)
      report("Detached \(Paths.abbreviate(holder)) from \(branch)")
      return branch
    case 1:
      return free
    default:
      return nil
    }
  }

  /// Returns `branch` when git can create it in `repository` (or it exists), else asks what to do as an existing branch
  /// stands in its way (`SpaceGit.refConflict`), e.g. `feat/login/allow-x` for `feat/login`: a free name offered,
  /// the existing branch when not checked out, another name typed, or skipping the repository (nil). `planned` are the
  /// branches about to be created in it.
  func resolveRefConflict(_ branch: String, repository: LocalRepository, planned: Set<String>) throws -> String? {
    let existing = SpaceGit.localBranches(in: repository.path) + planned
    var candidate = branch
    while !existing.contains(candidate), let conflict = SpaceGit.refConflict(candidate, among: existing) {
      let free = SpaceGit.freeRefName(candidate, conflict: conflict, among: existing)
      let reusable = !planned.contains(conflict) && !SpaceGit.isCheckedOut(conflict, in: repository.path)
      var items = ["Use \(free)"]
      if reusable {
        items.append("Use the existing \(conflict)")
      }
      items += ["Type another name…", "Skip \(repository.name)"]
      let picked: Int
      do {
        picked = try prompter.pickOne(
          "\(repository.name): \(candidate) cannot be created, the branch \(conflict) exists", items: items,
          preselected: 0)
      } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
        picked = 0
      }
      if picked == 0 {
        candidate = free
      } else if reusable && picked == 1 {
        candidate = conflict
      } else if picked == items.count - 2 {
        let typed = try prompter.text("Branch of \(repository.name)", initial: free).trimmingCharacters(
          in: .whitespaces)
        guard !typed.isEmpty else {
          return nil
        }
        candidate = typed
      } else {
        return nil
      }
    }
    return candidate
  }

  /// Adds the `planned` worktrees to `space`, those of different repositories at once, and returns the failures.
  private func addWorktrees(_ planned: [(repository: String, directory: String, branch: String)], in space: Space)
    -> [String]
  {
    var order: [String] = []
    var byRepository: [String: [(directory: String, branch: String)]] = [:]
    for item in planned {
      if byRepository[item.repository] == nil {
        order.append(item.repository)
      }
      byRepository[item.repository, default: []].append((item.directory, item.branch))
    }
    if !planned.isEmpty {
      report("Adding \(planned.map(\.directory).joined(separator: ", "))…")
    }
    let groups = Concurrent.Shared((order: order, byRepository: byRepository, report: report))
    let failures = Concurrent.Locked([String]())
    Concurrent.perform(order.count) { index in
      let repository = groups.value.order[index]
      for (directory, branch) in groups.value.byRepository[repository] ?? [] {
        do {
          try SpaceGit.addWorktree(repository: repository, path: space.path + "/" + directory, branch: branch)
          groups.value.report("Added \(directory) on \(branch)")
        } catch {
          let name = repository.split(separator: "/").suffix(2).joined(separator: "/")
          failures.withLock { $0.append("\(name): could not add \(directory) on \(branch): \(error)") }
        }
      }
    }
    return failures.withLock { $0 }
  }

  /// Adds the context `reference` (a URL, or a directory relative to `base`) to `space`'s `contexts`, with `note` when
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
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
        throw SpaceStore.Failure(description: "\(reference) is neither a URL nor a directory")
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
        text = SpaceYAML.replace(
          key: "contextsIgnored", with: .list(ignored.map { .scalar($0) }),
          in: SpaceYAML.remove(key: "contexts_ignored", in: text))
      }
      try text.write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
    report("Added \(reference) to \(space.directory)")
    return try SpaceSync(settings: settings, report: report).syncLocal(space, store: store)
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
    return try SpaceSync(settings: settings, report: report).syncLocal(space, store: store)
  }

  /// Replaces each epic ticket of `choices` with the child picked for the branch, recorded in the space's `tasks`.
  /// Without trackers, or when the tracker cannot tell, the choices are kept.
  /// Returns `ticket`, or the one of its open children picked when it is an epic (what the clipboard's Jira actions
  /// ask first); `ticket` when there is no tracker or it cannot be fetched.
  public func pickEpicOrChild(_ ticket: String) throws -> String {
    guard let tracking else {
      return ticket
    }
    let tracker: Tracker
    let task: TrackerTask
    do {
      tracker = try tracking.trackers.tracker(nil)
      task = try tracker.task(ticket)
    } catch {
      report("Could not fetch \(tracking.link(ticket)): \(error)")
      return ticket
    }
    guard task.isEpic else {
      return ticket
    }
    let children = try tracker.children(of: ticket).filter { $0.stage != .done }
    guard !children.isEmpty else {
      return ticket
    }
    let items = ["\(ticket): \(task.title) (the epic)"] + children.map { "\($0.key): \($0.title) (\($0.status))" }
    let index = try prompter.pickOne("The epic \(ticket) or one of its issues", items: items, preselected: 0)
    return index == 0 ? ticket : children[index - 1].key
  }

  func pickChildren(of choices: [String: BranchChoice], in space: Space) throws -> [String: BranchChoice] {
    guard let tracking else {
      return choices
    }
    var replaced: [String: BranchChoice] = [:]
    var picked: [String: TrackerTask] = [:]
    for ticket in Set(choices.values.compactMap(\.ticket)).sorted() {
      let tracker: Tracker
      let task: TrackerTask
      do {
        let name = space.config.tasks.first { $0.key == ticket }?.tracker
        tracker = try tracking.trackers.tracker(name)
        task = try tracker.task(ticket)
      } catch {
        report("Could not fetch \(tracking.link(ticket)): \(error)")
        continue
      }
      guard task.isEpic else {
        continue
      }
      let children = try tracker.children(of: ticket).filter { $0.stage != .done }
      guard !children.isEmpty else {
        report("\(tracker.url(of: ticket)) is an epic without open issues: branching on it")
        continue
      }
      let index = try prompter.pickOne(
        "Issue of the epic \(ticket)", items: children.map { "\($0.key): \($0.title) (\($0.status))" })
      picked[ticket] = children[index]
    }
    for (repository, choice) in choices {
      var updated = choice
      if let ticket = choice.ticket, let child = picked[ticket] {
        updated.ticket = child.key
        updated.title = child.title
      }
      replaced[repository] = updated
    }
    try record(tasks: picked.values.map(\.key).sorted(), in: space)
    return replaced
  }

  /// Appends the tickets missing from the space's `tasks`, under its lock.
  public func record(tasks keys: [String], in space: Space) throws {
    guard !keys.isEmpty else {
      return
    }
    try SpaceLock.with(space: space.path) {
      let current = store.load(space.path)
      let missing = keys.filter { key in !current.config.tasks.contains { $0.key == key } }
      guard !missing.isEmpty else {
        return
      }
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      let tasks = current.config.tasks + missing.map { SpaceTask(key: $0) }
      try SpaceYAML.replace(key: "tasks", with: SpaceYAML.value(of: tasks), in: text)
        .write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
  }

  /// The note of the context `record(origin:in:)` adds.
  public static let originNote = "origin thread"

  /// Sets the space's `origin` to `url` (what `space create --origin` does), under its lock, and adds it as a context
  /// noted `origin thread`. Returns the space once synced, its `AGENTS.md` telling about the origin.
  @discardableResult
  public func record(origin url: String, in space: Space) throws -> Space {
    guard url.contains("://") else {
      throw SpaceStore.Failure(description: "The origin must be a URL, not \(url)")
    }
    try SpaceLock.with(space: space.path) {
      let current = store.load(space.path)
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      try SpaceYAML.replace(key: "origin", with: .scalar(url), in: text, after: "type")
        .write(toFile: current.configPath, atomically: true, encoding: .utf8)
    }
    return try addContext(url, note: Self.originNote, to: space)
  }

  /// Moves each ticket that got a branch from To Do to In Progress, and claims it; failures are reported, never thrown.
  func startProgress(on tickets: [String], in space: Space) {
    guard let tracking else {
      return
    }
    for ticket in tickets {
      let name = space.config.tasks.first { $0.key == ticket }?.tracker
      report("Starting \(tracking.link(ticket, tracker: name))…")
      do {
        try tracking.move(ticket, tracker: name, from: .toDo, to: .inProgress, preferred: "In Progress")
        try tracking.claim(ticket, tracker: name)
      } catch {
        report("Could not start \(tracking.link(ticket, tracker: name)): \(error)")
      }
    }
  }

  /// Returns the branch name of a new worktree of `repository` in `space`: the ticket chosen, and as the title the space
  /// name's words for the directory's ticket, else the choice's or the task's title.
  public func branchName(in space: Space, repository: String, choice: BranchChoice) -> String {
    let template = settings.branchTemplate(space: space.config, repository: repository)
    let directoryTicket = SpaceName.ticket(in: SpaceName.undated(space.directory))
    let task = space.config.tasks.first { $0.key == choice.ticket }
    var title = SpaceName.undated(space.directory)
    if let directoryTicket, title.hasPrefix(directoryTicket) {
      title = String(title.dropFirst(directoryTicket.count))
    }
    if choice.ticket != nil, choice.ticket != directoryTicket, let taskTitle = choice.title ?? task?.title {
      title = taskTitle
    } else if Slug.make(title).isEmpty {
      title = task?.title ?? space.config.tasks.first?.title ?? SpaceName.undated(space.directory)
    }
    return template.render(type: choice.type, ticket: choice.ticket, title: title)
  }

  /// Returns the branch of each worktree repository: the type `givenType`, else asked, and the ticket picked among the
  /// space's when it has several (the directory's preselected); asked once for every repository, or for each.
  public func branchChoices(for worktrees: [RepositoryRequest], in space: Space, givenType: String?) throws -> [String:
    BranchChoice]
  {
    guard !worktrees.isEmpty else {
      return [:]
    }
    let tickets = space.tickets
    let asksTicket = tickets.count > 1
    if let givenType, !asksTicket {
      let choice = BranchChoice(type: givenType, ticket: tickets.first)
      return Dictionary(worktrees.map { ($0.repository.name, choice) }, uniquingKeysWith: { first, _ in first })
    }
    let question = givenType == nil ? (asksTicket ? "branch type and ticket" : "branch type") : "ticket"
    let same: Bool
    if worktrees.count == 1 {
      same = true
    } else {
      do {
        same = try prompter.confirm("Same \(question) for every repository?", default: true)
      } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
        same = true
      }
    }
    func ask(_ suffix: String, offering repository: LocalRepository?) throws -> BranchChoice {
      let types = BranchTemplate.types
      var type = givenType ?? types[0]
      var onDefault = false
      if givenType == nil {
        let defaultBranch = repository.map { Self.defaultBranch(of: $0) }
        let offset = defaultBranch == nil ? 0 : 1
        let items = (defaultBranch.map { ["\($0) (origin/HEAD, no new branch)"] } ?? []) + types
        do {
          let picked = try prompter.pickOne("Branch type" + suffix, items: items, preselected: 0)
          onDefault = picked < offset
          type = onDefault ? types[0] : types[picked - offset]
        } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
          type = types[0]
        }
      }
      let ticket: String?
      if asksTicket {
        do {
          ticket = tickets[try prompter.pickOne("Ticket" + suffix, items: tickets, preselected: 0)]
        } catch let cancelled as PromptCancelled where cancelled.isNoTerminal {
          ticket = tickets[0]
        }
      } else {
        ticket = tickets.first
      }
      return BranchChoice(type: type, ticket: ticket, defaultBranch: onDefault)
    }
    func offered(_ request: RepositoryRequest) -> LocalRepository? {
      return Self.isNamedLike(space, request.repository) ? request.repository : nil
    }
    if same {
      let choice = try ask("", offering: worktrees.count == 1 ? offered(worktrees[0]) : nil)
      return Dictionary(worktrees.map { ($0.repository.name, choice) }, uniquingKeysWith: { first, _ in first })
    }
    var result: [String: BranchChoice] = [:]
    for request in worktrees {
      result[request.repository.name] = try ask(" of \(request.repository.name)", offering: offered(request))
    }
    return result
  }
}
