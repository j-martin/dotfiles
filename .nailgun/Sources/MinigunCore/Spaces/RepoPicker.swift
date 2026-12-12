import Foundation

/// The repo picker of `space create` and `space add`: one multiselect of the favorite repos (the `favoriteRepos`
/// setting), the clones and every GitHub repo, ⌃F (⌘F in nailgun) adding or removing a favorite; missing clones are
/// cloned.
public struct RepoPicker {
  public var settings: SpacesSettings
  public var prompter: Prompter
  public var report: (String) -> Void
  /// The GitHub repos the user can open, `<org>/<repo>`.
  public var gitHubRepos: [String]
  /// Writes the favorite repos to the private settings.
  public var saveFavorites: ([String]) throws -> Void

  /// The key adding or removing the highlighted repo from the favorites.
  public static let favoriteKey = PromptKey(key: "f", title: "adds or removes a favorite")

  /// A row of the multiselect.
  public struct Row: Equatable, Sendable {
    public var repo: String
    /// Why it is listed: `favorite`, `cloned`, or nil for a GitHub repo.
    public var source: String?
    /// The checkout, when given as a path, e.g. a repo outside the checkouts folder.
    public var path: String?

    /// Returns a row.
    public init(repo: String, source: String?, path: String? = nil) {
      self.repo = repo
      self.source = source
      self.path = path
    }

    /// The text shown and matched, a favorite starred.
    public var label: String {
      if source == "favorite" {
        return "★ \(repo)"
      }
      return source.map { "\(repo)  · \($0)" } ?? repo
    }
  }

  /// Returns the picker.
  public init(
    settings: SpacesSettings, prompter: Prompter, report: @escaping (String) -> Void, gitHubRepos: [String],
    saveFavorites: @escaping ([String]) throws -> Void
  ) {
    self.settings = settings
    self.prompter = prompter
    self.report = report
    self.gitHubRepos = gitHubRepos
    self.saveFavorites = saveFavorites
  }

  /// Returns the rows of the multiselect: the `favorites`, then the clones, then the other GitHub repos, each once and
  /// none of `exclude`.
  public static func rows(favorites: [String], clones: [LocalRepo], gitHubRepos: [String], exclude: Set<String>)
    -> [Row]
  {
    var rows: [Row] = []
    var seen = exclude
    func add(_ row: Row) {
      if seen.insert(row.repo).inserted {
        rows.append(row)
      }
    }
    for repo in favorites {
      add(Row(repo: repo, source: "favorite"))
    }
    for clone in clones {
      add(Row(repo: clone.name, source: "cloned"))
    }
    for repo in gitHubRepos {
      add(Row(repo: repo, source: nil))
    }
    return rows
  }

  /// Returns `favorites` with `repo` added at the end, or removed when it is one.
  public static func toggled(_ repo: String, in favorites: [String]) -> [String] {
    return favorites.contains(repo) ? favorites.filter { $0 != repo } : favorites + [repo]
  }

  /// Asks for the repos, `exclude` (`<org>/<repo>`) left out; ⌃F on a repo adds it to the favorites or removes it,
  /// saving them, then asks again with the same marks.
  public func pick(exclude: Set<String> = []) throws -> [RepoRequest] {
    var favorites = settings.favoriteRepos
    var marked: Set<String> = []
    let clones = LocalRepos.list(checkouts: settings.checkouts)
    while true {
      let rows = Self.rows(favorites: favorites, clones: clones, gitHubRepos: gitHubRepos, exclude: exclude)
      guard !rows.isEmpty else {
        return []
      }
      let preselected = Set(rows.indices.filter { marked.contains(rows[$0].repo) })
      let outcome = try prompter.pick(
        "Repos", items: rows.map(\.label), multiple: true, preselected: preselected, keys: [Self.favoriteKey])
      switch outcome {
      case .picked(let picked):
        return try resolve(picked.map { rows[$0] }, clones: clones)
      case .key(_, let highlighted, let markedIndices):
        marked = Set(markedIndices.map { rows[$0].repo })
        let repo = rows[highlighted].repo
        favorites = Self.toggled(repo, in: favorites)
        try saveFavorites(favorites)
        report(favorites.contains(repo) ? "Added \(repo) to the favorites" : "Removed \(repo) from the favorites")
      }
    }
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
      return path.map { RepoRequest(repo: LocalRepo(path: $0, name: row.repo)) }
    }
  }
}
