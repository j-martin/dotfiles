import Foundation

/// The repository picker of `space create` and `space add`: one multiselect of the favorite repositories (the `favoriteRepositories`
/// setting), the clones and every GitHub repository, ⌃F (⌘F in nailgun) adding or removing a favorite; missing clones are
/// cloned.
public struct RepositoryPicker {
  public var settings: SpacesSettings
  public var prompter: Prompter
  public var report: (String) -> Void
  /// The GitHub repositories the user can open, `<org>/<repository>`.
  public var gitHubRepositories: [String]
  /// Writes the favorite repositories to the private settings.
  public var saveFavorites: ([String]) throws -> Void

  /// The key adding or removing the highlighted repository from the favorites.
  public static let favoriteKey = PromptKey(key: "f", title: "adds or removes a favorite")

  /// A row of the multiselect.
  public struct Row: Equatable, Sendable {
    public var repository: String
    /// Why it is listed: `current` (the checkout `space create` runs in), `favorite`, `cloned`, or nil for a GitHub
    /// repository.
    public var source: String?
    /// The checkout, when given as a path, e.g. a repository outside the checkouts directory.
    public var path: String?

    /// Returns a row.
    public init(repository: String, source: String?, path: String? = nil) {
      self.repository = repository
      self.source = source
      self.path = path
    }

    /// The text shown and matched, a favorite starred.
    public var label: String {
      if source == "favorite" {
        return "★ \(repository)"
      }
      return source.map { "\(repository)  · \($0)" } ?? repository
    }
  }

  /// Returns the picker.
  public init(
    settings: SpacesSettings, prompter: Prompter, report: @escaping (String) -> Void, gitHubRepositories: [String],
    saveFavorites: @escaping ([String]) throws -> Void
  ) {
    self.settings = settings
    self.prompter = prompter
    self.report = report
    self.gitHubRepositories = gitHubRepositories
    self.saveFavorites = saveFavorites
  }

  /// Returns the rows of the multiselect: the `favorites`, then the clones, then the other GitHub repositories, each once and
  /// none of `exclude`.
  public static func rows(
    favorites: [String], clones: [LocalRepository], gitHubRepositories: [String], exclude: Set<String>
  )
    -> [Row]
  {
    var rows: [Row] = []
    var seen = exclude
    func add(_ row: Row) {
      if seen.insert(row.repository).inserted {
        rows.append(row)
      }
    }
    for repository in favorites {
      add(Row(repository: repository, source: "favorite"))
    }
    for clone in clones {
      add(Row(repository: clone.name, source: "cloned"))
    }
    for repository in gitHubRepositories {
      add(Row(repository: repository, source: nil))
    }
    return rows
  }

  /// Returns `favorites` with `repository` added at the end, or removed when it is one.
  public static func toggled(_ repository: String, in favorites: [String]) -> [String] {
    return favorites.contains(repository) ? favorites.filter { $0 != repository } : favorites + [repository]
  }

  /// Asks for the repositories, `exclude` (`<org>/<repository>`) left out, `current` listed first and marked; ⌃F on a
  /// repository adds it to the favorites or removes it, saving them, then asks again with the same marks.
  public func pick(exclude: Set<String> = [], current: LocalRepository? = nil) throws -> [RepositoryRequest] {
    var favorites = settings.favoriteRepositories
    var marked: Set<String> = current.map { [$0.name] } ?? []
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    while true {
      var rows = Self.rows(
        favorites: favorites, clones: clones, gitHubRepositories: gitHubRepositories, exclude: exclude)
      if let current, !exclude.contains(current.name) {
        rows.removeAll { $0.repository == current.name }
        rows.insert(Row(repository: current.name, source: "current", path: current.path), at: 0)
      }
      guard !rows.isEmpty else {
        return []
      }
      let preselected = Set(rows.indices.filter { marked.contains(rows[$0].repository) })
      let outcome = try prompter.pick(
        "Repositories", items: rows.map(\.label), multiple: true, preselected: preselected, keys: [Self.favoriteKey])
      switch outcome {
      case .picked(let picked):
        return try resolve(picked.map { rows[$0] }, clones: clones)
      case .key(_, let highlighted, let markedIndices):
        marked = Set(markedIndices.map { rows[$0].repository })
        let repository = rows[highlighted].repository
        favorites = Self.toggled(repository, in: favorites)
        try saveFavorites(favorites)
        report(
          favorites.contains(repository)
            ? "Added \(repository) to the favorites" : "Removed \(repository) from the favorites")
      }
    }
  }

  /// Returns the requests for `rows`, cloning the repositories that have no clone yet.
  func resolve(_ rows: [Row], clones: [LocalRepository]) throws -> [RepositoryRequest] {
    let missing = rows.filter { row in row.path == nil && !clones.contains { $0.name == row.repository } }.compactMap {
      GitClone.target($0.repository)
    }
    var cloned: [String: String] = [:]
    if !missing.isEmpty {
      report("Cloning \(missing.map(\.name).joined(separator: ", "))…")
      let result = GitClone.clone(missing, checkouts: settings.checkouts)
      if !result.failures.isEmpty {
        throw SpaceStore.Failure(description: "Could not clone:\n" + result.failures.joined(separator: "\n"))
      }
      for target in missing {
        cloned[target.name] = result.directories[target.path]
      }
    }
    return rows.compactMap { row in
      let path = row.path ?? clones.first { $0.name == row.repository }?.path ?? cloned[row.repository]
      return path.map { RepositoryRequest(repository: LocalRepository(path: $0, name: row.repository)) }
    }
  }
}
