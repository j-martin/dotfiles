import Foundation

/// The repo picker of `space create` and `space add`: groups first, then one multiselect of the groups' repos (marked),
/// the clones and every GitHub repo; missing clones are cloned, and the selection can be saved as a group.
public struct RepoPicker {
  public var settings: SpacesSettings
  public var prompter: Prompter
  public var report: (String) -> Void
  /// The GitHub repos the user can open, `<org>/<repo>`.
  public var gitHubRepos: [String]
  /// Writes a new group to the private settings.
  public var saveGroup: (RepoGroup) throws -> Void

  /// A row of the multiselect.
  public struct Row: Equatable, Sendable {
    public var repo: String
    public var kind: SpaceRepoKind
    /// Why it is listed: its group, `cloned`, or nil for a GitHub repo.
    public var source: String?
    /// The checkout, when given as a path, e.g. a repo outside the checkouts folder.
    public var path: String?

    /// Returns a row.
    public init(repo: String, kind: SpaceRepoKind, source: String?, path: String? = nil) {
      self.repo = repo
      self.kind = kind
      self.source = source
      self.path = path
    }

    /// The text shown and matched.
    public var label: String {
      return source.map { "\(repo)  · \($0)" } ?? repo
    }
  }

  /// What was picked.
  public struct Selection: Equatable, Sendable {
    public var requests: [RepoRequest]
    /// The groups picked in the first step.
    public var groups: [String]
  }

  /// Returns the picker.
  public init(
    settings: SpacesSettings, prompter: Prompter, report: @escaping (String) -> Void, gitHubRepos: [String],
    saveGroup: @escaping (RepoGroup) throws -> Void
  ) {
    self.settings = settings
    self.prompter = prompter
    self.report = report
    self.gitHubRepos = gitHubRepos
    self.saveGroup = saveGroup
  }

  /// Returns the rows of the multiselect: the picked groups' repos, then those `offered` (e.g. the space's groups'
  /// remaining repos), then the clones, then the other GitHub repos, each once and none of `exclude`.
  public static func rows(
    picked: [RepoGroups.Expanded], offered: [RepoGroups.Expanded], clones: [LocalRepo], gitHubRepos: [String],
    exclude: Set<String>
  ) -> [Row] {
    var rows: [Row] = []
    var seen = exclude
    func add(_ row: Row) {
      if seen.insert(row.repo).inserted {
        rows.append(row)
      }
    }
    for expanded in picked + offered {
      add(Row(repo: expanded.repo, kind: expanded.kind, source: expanded.group))
    }
    for clone in clones {
      add(Row(repo: clone.name, kind: .worktree, source: "cloned"))
    }
    for repo in gitHubRepos {
      add(Row(repo: repo, kind: .worktree, source: nil))
    }
    return rows
  }

  /// Asks for the repos, `offerGroups` listing their remaining repos first (e.g. the space's `groups` in `space add`),
  /// `exclude` (`<org>/<repo>`) left out.
  public func pick(offerGroups: [String] = [], exclude: Set<String> = []) throws -> Selection {
    let groups = settings.repoGroups
    var pickedGroups: [String] = []
    if !groups.isEmpty {
      let labels = groups.map { "\($0.title) (\(RepoGroups.expand([$0.title], in: groups).count))" }
      let indices = try prompter.pick(
        "Repo groups (⏎ without marks picks the highlighted one, esc for repos only)", items: labels, multiple: true,
        preselected: [])
      pickedGroups = indices.map { groups[$0].title }
    }
    let picked = RepoGroups.expand(pickedGroups, in: groups)
    let offered = RepoGroups.expand(offerGroups, in: groups)
    let clones = LocalRepos.list(checkouts: settings.checkouts)
    let rows = Self.rows(
      picked: picked, offered: offered, clones: clones, gitHubRepos: gitHubRepos, exclude: exclude)
    guard !rows.isEmpty else {
      return Selection(requests: [], groups: pickedGroups)
    }
    let marked = Set(rows.indices.filter { index in picked.contains { $0.repo == rows[index].repo } })
    let chosen = try prompter.pick("Repos", items: rows.map(\.label), multiple: true, preselected: marked).map {
      rows[$0]
    }
    let requests = try resolve(chosen, clones: clones)
    if chosen.count > 1, Set(chosen.map(\.repo)) != Set(picked.map(\.repo)),
      try prompter.confirm("Save these \(chosen.count) repos as a group?", default: false)
    {
      let title = try prompter.text("Group title", initial: "")
      if !title.isEmpty {
        try saveGroup(RepoGroup(title: title, repos: chosen.map { RepoGroup.Member(repo: $0.repo, kind: $0.kind) }))
        report("Saved the group \(title)")
      }
    }
    return Selection(requests: requests, groups: pickedGroups)
  }

  /// Returns the requests for `rows`, cloning the repos that have no clone yet.
  func resolve(_ rows: [Row], clones: [LocalRepo]) throws -> [RepoRequest] {
    let missing = rows.filter { row in row.path == nil && !clones.contains { $0.name == row.repo } }.compactMap {
      GitClone.target($0.repo)
    }
    var cloned: [String: String] = [:]
    if !missing.isEmpty {
      report("Cloning \(missing.map(\.name).joined(separator: ", "))…")
      let result = GitClone.clone(missing, checkouts: settings.checkouts)
      if !result.failures.isEmpty {
        throw SpaceStore.Failure(description: "Could not clone:\n" + result.failures.joined(separator: "\n"))
      }
      for target in missing {
        cloned[target.name] = result.folders[target.path]
      }
    }
    return rows.compactMap { row in
      let path = row.path ?? clones.first { $0.name == row.repo }?.path ?? cloned[row.repo]
      return path.map { RepoRequest(repo: LocalRepo(path: $0, name: row.repo), kind: row.kind) }
    }
  }
}
