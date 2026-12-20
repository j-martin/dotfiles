import Foundation

/// Spaces of a GitHub PR: review spaces (`type: ephemeral`, `subtype: review`, named as a work space of the PR is,
/// e.g. `<date>-<ticket>-<title>`), holding a worktree of its head, filled with its tickets, links, related
/// PRs, the other PRs of its tickets and a summary in `NOTES.md`, and kept on the PR's head by sync; and work spaces
/// (`type: work`) filled the same way, named after its ticket.
public struct SpaceReview {
  public var actions: SpaceActions
  public var pullRequests: PullRequestSource
  public var contexts: SpaceContextFinder?
  /// Whether someone answers prompts: unattended, the other PRs of the tickets are listed, none checked out.
  public var interactive: Bool
  /// The other PRs of the tickets already picked (see `pickOtherPullRequests(url:)`), checked out without asking; nil
  /// to pick them when filling the space.
  public var picked: [String]?

  /// Returns the review helper.
  public init(
    actions: SpaceActions, pullRequests: PullRequestSource, contexts: SpaceContextFinder? = nil,
    interactive: Bool = true, picked: [String]? = nil
  ) {
    self.actions = actions
    self.pullRequests = pullRequests
    self.contexts = contexts
    self.interactive = interactive
    self.picked = picked
  }

  /// The parts of a PR URL.
  public struct Reference: Equatable, Sendable {
    public var owner: String
    public var repository: String
    public var number: Int

    /// `<owner>/<repository>`.
    public var name: String {
      return owner + "/" + repository
    }

    /// Whether it is the same PR as `other`, the case of their repositories aside.
    public func isSamePullRequest(as other: Reference) -> Bool {
      return name.lowercased() == other.name.lowercased() && number == other.number
    }

    /// The local ref the PR's head is fetched to.
    public var ref: String {
      return "refs/remotes/origin/pr/\(number)"
    }
  }

  /// Returns the parts of a GitHub PR URL, nil for another URL.
  public static func reference(_ url: String) -> Reference? {
    guard let match = url.firstMatch(of: /github\.com\/([^\/]+)\/([^\/]+)\/pull\/([0-9]+)/), let number = Int(match.3)
    else {
      return nil
    }
    return Reference(owner: String(match.1), repository: String(match.2), number: number)
  }

  /// Returns the directory name of a review space, named as a work space of the PR is (see
  /// `SpaceName.name(repo:number:title:head:)`), e.g. `<date>-PLT-1234-fix-the-login`.
  public static func directory(_ reference: Reference, title: String, head: String?, date: Date) -> String {
    let name = SpaceName.name(repository: reference.repository, number: reference.number, title: title, head: head)
    return SpaceName.directory(name: name, date: date)
  }

  /// Returns the name of the background terminal filling the review space of the PR, e.g. `review-api-7`: at most
  /// 32 characters, as `hc` allows.
  public static func terminalName(_ reference: Reference) -> String {
    let number = "-\(reference.number)"
    return String(("review-" + Slug.make(reference.repository)).prefix(32 - number.count)) + number
  }

  /// Returns the review space the PR at `url` already has, nil when none or not a PR URL.
  public func existing(url: String) -> Space? {
    return Self.reference(url).flatMap(existing)
  }

  /// Creates the review space of the PR at `url`, filled from the PR unless `populate` is false (see `populate(url:)`),
  /// or returns the one it already has. Returns nil when aborted.
  public func create(url: String, date: Date = Date(), populate: Bool = true) throws -> Space? {
    guard let reference = Self.reference(url) else {
      throw SpaceStore.Failure(description: "\(url) is not a GitHub pull request")
    }
    let pr = try pullRequests.pullRequest(url: url)
    if let existing = existing(reference) {
      actions.report("\(reference.name)#\(reference.number) already has \(Paths.abbreviate(existing.path))")
      return existing
    }
    actions.report("Fetching \(reference.name)#\(reference.number)…")
    guard let target = GitClone.target(reference.name, defaultOrg: nil) else {
      throw SpaceStore.Failure(description: "Cannot clone \(reference.name)")
    }
    let cloned = GitClone.clone([target], checkouts: actions.settings.checkouts)
    guard let checkout = cloned.directories[target.path] else {
      throw SpaceStore.Failure(description: cloned.failures.joined(separator: "\n"))
    }
    try fetch(reference, base: pr.base, in: checkout)
    let mode = try worktreeMode(of: reference, head: pr.head, in: checkout)
    guard let mode else {
      return nil
    }
    let path = actions.store.root + "/" + Self.directory(reference, title: pr.title, head: pr.head, date: date)
    guard !FileManager.default.fileExists(atPath: path) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(path)) already exists")
    }
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    let config = SpaceYAML.replace(
      key: "name", with: .scalar(SpaceRename.suggestion(for: Space(path: path))),
      in: SpaceActions.template(ticket: nil, type: .ephemeral, subtype: .review))
    try config.write(toFile: path + "/" + Space.configFile, atomically: true, encoding: .utf8)
    _ = try actions.addPullRequest(pr.url, state: pr.state, to: actions.store.load(path))
    let worktree = path + "/" + Self.worktreeDirectory(reference, taken: [])
    try addWorktree(at: worktree, reference: reference, head: pr.head, mode: mode, in: checkout)
    actions.report("Created \(Paths.abbreviate(path))")
    let space = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(
      actions.store.load(path), store: actions.store)
    return populate ? try self.populate(space, pr: pr, reference: reference, worktree: worktree) : space
  }

  /// Creates the work space of the PR at `url`, named after its ticket and title (see
  /// `SpaceName.name(repo:number:title:head:)`), or opens the one already holding its ticket, with `repositories` and the PR
  /// checked out unless the space has it, then fills it as a review space is (see `populate`). Returns the space, nil
  /// when aborted.
  public func createSpace(url: String, date: Date = Date(), repositories: [RepositoryRequest] = [], type: String? = nil)
    throws
    -> Space?
  {
    guard let reference = Self.reference(url) else {
      throw SpaceStore.Failure(description: "\(url) is not a GitHub pull request")
    }
    let pr = try pullRequests.pullRequest(url: url)
    let name = SpaceName.name(
      repository: reference.repository, number: reference.number, title: pr.title, head: pr.head)
    let space = try actions.create(typed: name, date: date, repositories: repositories, type: type)
    if space.config.prs.contains(where: { $0.url == url }) {
      return space
    }
    guard let worktree = try checkOut(url: url, into: space) else {
      return nil
    }
    return try populate(actions.store.load(space.path), pr: pr, reference: reference, worktree: worktree)
  }

  /// Checks the PR at `url` out as a worktree of `space` on its head branch (detached when that branch is checked out
  /// elsewhere and that is what was picked, or without asking unless `ask`), and adds the PR to its `prs`. Returns the
  /// worktree, nil when aborted.
  public func checkOut(url: String, into space: Space, ask: Bool = true) throws -> String? {
    guard let (worktree, pr) = try addWorktree(of: url, into: space, ask: ask) else {
      return nil
    }
    let updated = try actions.addPullRequest(url, state: pr.state, to: space)
    _ = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(updated, store: actions.store)
    actions.report("Checked \(Self.label(url)) out in \(Paths.abbreviate(worktree))")
    return worktree
  }

  /// Adds the worktree of the PR at `url` to `space`, see `checkOut`, without recording it in `space.yaml`. Returns it
  /// with the PR, nil when aborted.
  private func addWorktree(of url: String, into space: Space, ask: Bool) throws -> (String, PullRequestInfo)? {
    guard let reference = Self.reference(url) else {
      throw SpaceStore.Failure(description: "\(url) is not a GitHub pull request")
    }
    let pr = try pullRequests.pullRequest(url: url)
    actions.report("Fetching \(reference.name)#\(reference.number)…")
    guard let target = GitClone.target(reference.name, defaultOrg: nil) else {
      throw SpaceStore.Failure(description: "Cannot clone \(reference.name)")
    }
    let cloned = GitClone.clone([target], checkouts: actions.settings.checkouts)
    guard let checkout = cloned.directories[target.path] else {
      throw SpaceStore.Failure(description: cloned.failures.joined(separator: "\n"))
    }
    try fetch(reference, base: pr.base, in: checkout)
    guard let mode = try worktreeMode(of: reference, head: pr.head, in: checkout, ask: ask) else {
      return nil
    }
    let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? [])
    let worktree = space.path + "/" + Self.worktreeDirectory(reference, taken: taken)
    try addWorktree(at: worktree, reference: reference, head: pr.head, mode: mode, in: checkout)
    return (worktree, pr)
  }

  /// Fills the review space of the PR at `url` from the PR, see `create`. Returns the space.
  public func populate(url: String) throws -> Space {
    guard let reference = Self.reference(url), let space = existing(reference) else {
      throw SpaceStore.Failure(description: "\(url) has no review space")
    }
    let pr = try pullRequests.pullRequest(url: url)
    let worktree = space.path + "/" + Self.worktreeDirectory(reference, taken: [])
    return try populate(space, pr: pr, reference: reference, worktree: worktree)
  }

  /// Picks the other PRs of the tickets of the PR at `url` to check out into its review space, created without
  /// filling it, so the picker shows before the space is filled in the background (see `picked`).
  public func pickOtherPullRequests(url: String) throws -> [String] {
    guard let reference = Self.reference(url), let space = existing(reference) else {
      throw SpaceStore.Failure(description: "\(url) has no review space")
    }
    let pr = try pullRequests.pullRequest(url: url)
    let worktree = space.path + "/" + Self.worktreeDirectory(reference, taken: [])
    let tickets = Self.tickets(of: pr, worktree: worktree)
    let named = Self.relatedPullRequests(in: pr.body ?? "", of: reference)
    let others = otherPullRequests(
      of: tickets, besides: reference, owner: reference.owner, known: space.config.prs.map(\.url) + named)
    return try pick(others, of: tickets)
  }

  /// Returns the arguments of `space review --populate` checking out `picked` without asking: a `--pick-pr` per PR,
  /// `--no-pick` for none.
  public static func pickArguments(_ picked: [String]) -> [String] {
    return picked.isEmpty ? ["--no-pick"] : picked.flatMap { ["--pick-pr", $0] }
  }

  /// Returns the directory of the worktree of the PR: `<repository>-<number>`, numbered when taken.
  static func worktreeDirectory(_ reference: Reference, taken: Set<String>) -> String {
    let base = "\(reference.repository)-\(reference.number)"
    var directory = base
    var number = 2
    while taken.contains(directory) {
      directory = base + "-\(number)"
      number += 1
    }
    return directory
  }

  private func existing(_ reference: Reference) -> Space? {
    return Self.existing(reference, in: actions.store)
  }

  /// Returns the review space of `store` the PR has, nil when none: the review space whose first PR it is.
  public static func existing(_ reference: Reference, in store: SpaceStore) -> Space? {
    return store.list().first { space in
      guard space.kind == .review, let first = space.config.prs.first.flatMap({ Self.reference($0.url) }) else {
        return false
      }
      return first.isSamePullRequest(as: reference)
    }
  }

  /// Returns `spaces` with those holding the PR at `url` in their `prs` first, keeping their order otherwise, each with
  /// whether it holds it; in their order for another URL.
  public static func holdingFirst(_ spaces: [Space], url: String) -> [(space: Space, holds: Bool)] {
    let marked = spaces.map { space in
      (space: space, holds: reference(url).map { holds(space, $0) } ?? false)
    }
    return marked.filter(\.holds) + marked.filter { !$0.holds }
  }

  /// Returns whether the PR is one of the `prs` of `space`.
  static func holds(_ space: Space, _ reference: Reference) -> Bool {
    return space.config.prs.contains { Self.reference($0.url)?.isSamePullRequest(as: reference) == true }
  }

  private func fetch(_ reference: Reference, base: String?, in checkout: String) throws {
    var refspecs = ["+refs/pull/\(reference.number)/head:\(reference.ref)"]
    if let base {
      refspecs.append("+refs/heads/\(base):refs/remotes/origin/\(base)")
    }
    try SpaceGit.git(["fetch", "--quiet", "origin"] + refspecs, in: checkout)
  }

  enum WorktreeMode {
    case newBranch, existingBranch, detached
  }

  /// Returns how to check the PR's head out: on its branch, or, when the branch is checked out elsewhere, on it once
  /// detached there or detached here, as picked (detached here without asking unless `ask`); nil when stopped.
  func worktreeMode(of reference: Reference, head: String?, in checkout: String, ask: Bool = true) throws
    -> WorktreeMode?
  {
    guard let head else {
      return .detached
    }
    guard SpaceGit.hasBranch(head, in: checkout) else {
      if let clash = SpaceGit.caseClash(head, in: checkout) {
        actions.report(
          "\(reference.name)#\(reference.number): its branch \(head) clashes with the branch \(clash) on this "
            + "case-insensitive disk, so it is checked out without its branch")
        return .detached
      }
      return .newBranch
    }
    let worktrees = (try? SpaceGit.git(["worktree", "list", "--porcelain"], in: checkout)) ?? ""
    let holder = worktrees.components(separatedBy: "\n\n").first { block in
      block.split(separator: "\n").contains { $0 == "branch refs/heads/\(head)" }
    }
    guard let holder else {
      return .existingBranch
    }
    guard ask else {
      return .detached
    }
    let directory = holder.split(separator: "\n").first.map { String($0.dropFirst("worktree ".count)) } ?? ""
    let shown = Paths.abbreviate(directory)
    let choice = try actions.prompter.pickOne(
      Self.branchQuestion(reference, head: head, directory: shown),
      items: [
        "Move \(head) here: detach it in \(shown), its files left as they are",
        "Check the PR's commit out here, detached: commits there are on no branch",
        "Stop",
      ], preselected: 0)
    switch choice {
    case 0:
      try SpaceGit.git(["switch", "--quiet", "--detach"], in: directory)
      actions.report("Detached \(shown) from \(head)")
      return .existingBranch
    case 1:
      return .detached
    default:
      return nil
    }
  }

  /// Returns the title of the question asked when the PR's head branch is checked out in `directory`, git checking a
  /// branch out in one worktree at a time.
  static func branchQuestion(_ reference: Reference, head: String, directory: String) -> String {
    return "\(reference.name)#\(reference.number): its branch \(head) is checked out in \(directory)"
  }

  private func addWorktree(
    at path: String, reference: Reference, head: String?, mode: WorktreeMode, in checkout: String
  ) throws {
    switch mode {
    case .detached:
      try SpaceGit.git(["worktree", "add", "--quiet", "--detach", path, reference.ref], in: checkout)
    case .existingBranch:
      try SpaceGit.git(["worktree", "add", "--quiet", path, head ?? ""], in: checkout)
      if (try? SpaceGit.git(["merge", "--ff-only", "--quiet", reference.ref], in: path)) == nil {
        actions.report("\(head ?? "") has local commits the PR lacks: it is left as it was")
      }
    case .newBranch:
      try SpaceGit.git(["worktree", "add", "--quiet", "-b", head ?? "", path, reference.ref], in: checkout)
    }
  }

  /// Fills `space` from the PR: its tickets, the links of its body, the PRs it names, the other PRs of its tickets
  /// (merged and closed included) picked to check out, and `NOTES.md`.
  func populate(_ space: Space, pr: PullRequestInfo, reference: Reference, worktree: String) throws -> Space {
    let tickets = Self.tickets(of: pr, worktree: worktree)
    try actions.record(tasks: tickets, in: space)
    try actions.addPullRequest(pr.url, state: pr.state, to: space)
    let related = Self.relatedPullRequests(in: pr.body ?? "", of: reference)
    let source = Concurrent.Shared(pullRequests)
    let states = (try? Concurrent.map(related) { (try? source.value.pullRequest(url: $0).state) ?? "open" }) ?? []
    for (url, state) in zip(related, states) {
      try actions.addPullRequest(url, state: state, to: space)
    }
    try checkOutPullRequests(of: tickets, besides: reference, owner: reference.owner, into: space)
    try writeNotes(of: pr, reference: reference, in: space)
    var populated = actions.store.load(space.path)
    if let contexts {
      let note = "from \(reference.repository)#\(reference.number)"
      populated = try contexts.record(
        ContextLinks.urls(in: pr.body ?? "").map { FoundLink(url: $0, note: note) }, in: populated)
    }
    return try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(populated, store: actions.store)
  }

  /// Returns the tickets of `pr`: those its head, title, body and commits in `worktree` name.
  static func tickets(of pr: PullRequestInfo, worktree: String) -> [String] {
    var text = [pr.head ?? "", pr.title, pr.body ?? ""].joined(separator: "\n")
    if let base = pr.base {
      text += "\n" + ((try? SpaceGit.git(["log", "--format=%B", "origin/\(base)..HEAD"], in: worktree)) ?? "")
    }
    return tickets(in: text, worktree: worktree)
  }

  /// Checks out into `space`, detached when their branch is checked out elsewhere, the PRs (merged and closed included)
  /// of `owner`'s repositories mentioning one of `tickets`, but the reviewed one, that are picked (see `pick(_:of:)`); a
  /// failing one is reported and skipped, the others left out are reported with the command checking them out.
  private func checkOutPullRequests(
    of tickets: [String], besides reference: Reference, owner: String, into space: Space
  )
    throws
  {
    let others = otherPullRequests(
      of: tickets, besides: reference, owner: owner, known: actions.store.load(space.path).config.prs.map(\.url))
    let picked = try self.picked.map { chosen in others.filter(chosen.contains) } ?? pick(others, of: tickets)
    let search = Concurrent.Shared(self)
    for url in others where !picked.contains(url) {
      actions.report("Left \(Self.label(url)) out: `space pr checkout \(url)` checks it out")
    }
    let added = Concurrent.Locked([String: (String, PullRequestInfo)]())
    let groups = Self.byRepository(picked)
    Concurrent.perform(groups.count) { index in
      for url in groups[index] {
        do {
          if let checkedOut = try search.value.addWorktree(of: url, into: space, ask: false) {
            added.withLock { $0[url] = checkedOut }
          }
        } catch {
          search.value.actions.report("Could not check \(Self.label(url)) out: \(error)")
        }
      }
    }
    let checkedOut = added.withLock { $0 }
    for url in picked {
      if let (worktree, pr) = checkedOut[url] {
        try actions.addPullRequest(url, state: pr.state, to: space)
        actions.report("Checked \(Self.label(url)) out in \(Paths.abbreviate(worktree))")
      }
    }
  }

  /// Returns the PRs (merged and closed included) of `owner`'s repositories mentioning one of `tickets`, but the reviewed
  /// one and those `known`, each once.
  private func otherPullRequests(
    of tickets: [String], besides reference: Reference, owner: String, known: [String]
  ) -> [String] {
    guard !tickets.isEmpty else {
      return []
    }
    actions.report("Looking for the other PRs of \(tickets.map(actions.link).joined(separator: ", "))…")
    let search = Concurrent.Shared(self)
    let found =
      (try? Concurrent.map(tickets) { ticket -> [String] in
        do {
          return try search.value.pullRequests.pullRequests(mentioning: ticket, owner: owner)
        } catch {
          search.value.actions.report("Could not search the PRs of \(search.value.actions.link(ticket)): \(error)")
          return []
        }
      }) ?? []
    var seen = Set(known.compactMap { Self.reference($0) }.map { $0.name.lowercased() + "#\($0.number)" })
    var others: [String] = []
    for url in found.flatMap({ $0 }) {
      if let other = Self.reference(url), other != reference,
        seen.insert(other.name.lowercased() + "#\(other.number)").inserted
      {
        others.append(url)
      }
    }
    return others
  }

  /// The first row of the picker of the other PRs, highlighted: ⏎ on it goes on without any.
  static let noOtherPR = "Check out none of them"

  /// Returns the PRs of `urls` to check out, picked among them, none preselected, the latest updated first (see
  /// `byActivity`) after a `noOtherPR` row; none when not `interactive`, when that row alone is picked or when the
  /// pick is cancelled.
  private func pick(_ urls: [String], of tickets: [String]) throws -> [String] {
    guard interactive, !urls.isEmpty else {
      return []
    }
    let source = Concurrent.Shared(pullRequests)
    let infos = (try? Concurrent.map(urls) { try? source.value.pullRequest(url: $0) }) ?? []
    let sorted = Self.byActivity(urls.indices.map { (urls[$0], $0 < infos.count ? infos[$0] : nil) })
    let now = Date()
    do {
      let picked = try actions.prompter.pick(
        "Other PRs of \(tickets.joined(separator: ", ")) to check out",
        items: [Self.noOtherPR] + sorted.map { Self.pickItem($0.url, info: $0.info, now: now) }, multiple: true,
        preselected: [])
      return picked.filter { $0 > 0 }.sorted().map { sorted[$0 - 1].url }
    } catch is PromptCancelled {
      return []
    }
  }

  /// Returns the PRs the latest updated first, those whose update is unknown last, each in their order otherwise.
  static func byActivity(_ prs: [(url: String, info: PullRequestInfo?)]) -> [(url: String, info: PullRequestInfo?)] {
    return prs.enumerated().sorted { left, right in
      switch (left.element.info?.updatedAt, right.element.info?.updatedAt) {
      case (let a?, let b?) where a != b: return a > b
      case (.some, nil): return true
      case (nil, .some): return false
      default: return left.offset < right.offset
      }
    }.map(\.element)
  }

  /// Returns the line of the PR at `url` in the pick of the PRs to check out: `<owner>/<repository>#<number>`, its state and
  /// last activity, and its title when known.
  static func pickItem(_ url: String, info: PullRequestInfo?, now: Date = Date()) -> String {
    guard let info else {
      return label(url)
    }
    let state = info.state + (info.updatedAt.map { ", updated " + RelativeTime.ago($0, now: now) } ?? "")
    return "\(label(url)) (\(state))" + (info.title.isEmpty ? "" : " \(info.title)")
  }

  /// Returns the tickets of `text`, but the examples of the PR templates of the repository checked out in `worktree`.
  static func tickets(in text: String, worktree: String) -> [String] {
    let examples = Set(SpaceName.tickets(in: pullRequestTemplates(in: worktree)))
    return SpaceName.tickets(in: text).filter { !examples.contains($0) }
  }

  /// The files GitHub fills a new PR's body from, relative to the repository.
  static let templateFiles = [
    ".github/pull_request_template.md", ".github/PULL_REQUEST_TEMPLATE.md", "pull_request_template.md",
    "PULL_REQUEST_TEMPLATE.md", "docs/pull_request_template.md", "docs/PULL_REQUEST_TEMPLATE.md",
  ]

  /// Returns the PR templates of the repository checked out in `worktree`, whose example tickets, e.g. `PL-1234`, are none
  /// of the PR's.
  static func pullRequestTemplates(in worktree: String) -> String {
    let directory = worktree + "/.github/PULL_REQUEST_TEMPLATE"
    let more = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).map {
      ".github/PULL_REQUEST_TEMPLATE/" + $0
    }
    return (templateFiles + more).compactMap { try? String(contentsOfFile: worktree + "/" + $0, encoding: .utf8) }
      .joined(separator: "\n")
  }

  /// Returns `<owner>/<repository>#<number>` for a PR URL, the URL for another.
  static func label(_ url: String) -> String {
    return reference(url).map { "\($0.name)#\($0.number)" } ?? url
  }

  /// Returns the PR URLs grouped by repository, in their order: the worktrees of a repository are added one at a time, each repository's
  /// beside the others'.
  static func byRepository(_ urls: [String]) -> [[String]] {
    var groups: [String: Int] = [:]
    var result: [[String]] = []
    for url in urls {
      let repository = Self.reference(url)?.name.lowercased() ?? url
      if let index = groups[repository] {
        result[index].append(url)
      } else {
        groups[repository] = result.count
        result.append([url])
      }
    }
    return result
  }

  /// Returns the PRs named in `body`: their URLs, and `#<number>` after "depends on", "stacked on" or "based on".
  static func relatedPullRequests(in body: String, of reference: Reference) -> [String] {
    var urls: [String] = []
    for url in ContextLinks.urls(in: body) {
      if let other = Self.reference(url), other != reference {
        urls.append("https://github.com/\(other.name)/pull/\(other.number)")
      }
    }
    let lowered = body.lowercased()
    for match in lowered.matches(of: /(?:depends on|stacked on|based on)\s+#([0-9]+)/) {
      if let number = Int(match.1), number != reference.number {
        urls.append("https://github.com/\(reference.name)/pull/\(number)")
      }
    }
    var seen: Set<String> = []
    return urls.filter { seen.insert($0).inserted }
  }

  private func writeNotes(of pr: PullRequestInfo, reference: Reference, in space: Space) throws {
    let path = space.path + "/" + SpaceAgentsFile.notesName
    guard !FileManager.default.fileExists(atPath: path) else {
      return
    }
    let heading = (space.kind == .review ? "Review " : "") + "\(reference.repository)#\(reference.number): \(pr.title)"
    var lines = ["# " + heading, "", "- <\(pr.url)>"]
    if let author = pr.author {
      lines.append("- Author: \(author)")
    }
    if let base = pr.base {
      lines.append("- Base: `\(base)`" + (pr.head.map { " ← `\($0)`" } ?? ""))
    }
    lines.append("- State: \(pr.state)")
    if !pr.reviewers.isEmpty {
      lines.append("- Review requested from: " + pr.reviewers.joined(separator: ", "))
    }
    lines.append("")
    try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
  }

  /// Moves the review worktrees of `space` to their PR's new head when clean, listing the new commits in `NOTES.md`,
  /// and tells when the PR is merged or closed. Failures are reported, never thrown.
  public func refresh(_ space: Space) {
    guard space.kind == .review,
      let url = space.config.prs.first?.url, let reference = Self.reference(url)
    else {
      return
    }
    do {
      let pr = try pullRequests.pullRequest(url: url)
      if pr.state == "merged" || pr.state == "closed" {
        actions.report("\(reference.repository)#\(reference.number) is \(pr.state): `msr` archives \(space.directory)")
        return
      }
      for repository in space.config.repositories {
        try fastForward(space.path + "/" + repository.path, to: reference, base: pr.base, in: space)
      }
    } catch {
      actions.report("Could not refresh the review of \(url): \(error)")
    }
  }

  private func fastForward(_ worktree: String, to reference: Reference, base: String?, in space: Space) throws {
    guard let checkout = SpaceGit.mainCheckout(ofWorktree: worktree) else {
      return
    }
    if let name = SpaceNetworkSync.gitHubRepository(at: checkout), name.lowercased() != reference.name.lowercased() {
      return
    }
    try fetch(reference, base: base, in: checkout)
    let old = try SpaceGit.git(["rev-parse", "HEAD"], in: worktree).trimmingCharacters(in: .whitespacesAndNewlines)
    let new = try SpaceGit.git(["rev-parse", reference.ref], in: worktree)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard old != new else {
      return
    }
    let dirty = !(try SpaceGit.git(["status", "--porcelain"], in: worktree)).isEmpty
    let isAncestor = (try? SpaceGit.git(["merge-base", "--is-ancestor", old, new], in: worktree)) != nil
    guard !dirty, isAncestor else {
      actions.report(
        "\(Paths.abbreviate(worktree)) is not on the PR's new head: "
          + (dirty ? "it has changes" : "the PR was rewritten") + "; update it by hand")
      return
    }
    if SpaceGit.branch(at: worktree) == nil {
      try SpaceGit.git(["checkout", "--quiet", "--detach", new], in: worktree)
    } else {
      try SpaceGit.git(["merge", "--ff-only", "--quiet", new], in: worktree)
    }
    let log = try SpaceGit.git(["log", "--format=- %h %s", "\(old)..\(new)"], in: worktree)
    let notes = space.path + "/" + SpaceAgentsFile.notesName
    var text = (try? String(contentsOfFile: notes, encoding: .utf8)) ?? ""
    let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
    text += (text.hasSuffix("\n") || text.isEmpty ? "" : "\n") + "\n## New commits (\(stamp))\n\n" + log
    try text.write(toFile: notes, atomically: true, encoding: .utf8)
    actions.report("\(Paths.abbreviate(worktree)) moved to the PR's new head")
  }
}
