import Foundation

/// The directories `space cd` offers in a space, its root first, then its repositories, listed by name at once; their details
/// (branch, PR, last commit, changes, notes) are computed in the background, starting from the last ones cached.
public enum SpaceCd {
  /// A directory to go to and its row in the picker.
  public struct Choice: Equatable, Sendable {
    public var label: String
    public var path: String
    /// Its key in the cache of the details.
    public var key: String
  }

  /// Runs git with the arguments in the directory, returning its output, nil when it fails.
  public typealias Git = @Sendable ([String], String) -> String?

  /// Returns the root of `space`, then its repositories, by name.
  public static func choices(in space: Space) -> [Choice] {
    let root = Choice(label: "⏎ \(space.displayName) (the space root)", path: space.root, key: rootKey(of: space))
    return [root]
      + space.config.repositories.map { repository in
        let path = space.path + "/" + repository.path
        return Choice(label: repository.path, path: path, key: path)
      }
  }

  /// Returns the indices of `choices(in: space)` the directory picker offers: its repositories only when `withRoot` is false
  /// (already in the space), unless it has none.
  public static func offered(in space: Space, withRoot: Bool) -> [Int] {
    let all = Array(choices(in: space).indices)
    return withRoot || all.count == 1 ? all : Array(all.dropFirst())
  }

  /// Whether `space cd` shows the directory in Herdr rather than printing it: with `--switch`, else by default in a Herdr
  /// terminal (`terminal`, `$HC_TERMINAL_ID`) while Herdr runs, unless `--no-switch`.
  public static func switches(flag: Bool, noSwitch: Bool, terminal: String?, herdrRunning: Bool) -> Bool {
    if flag {
      return true
    }
    return !noSwitch && !(terminal ?? "").isEmpty && herdrRunning
  }

  /// The cache key of the details of `space`'s root, shared by the space picker and the root row.
  public static func rootKey(of space: Space) -> String {
    return "root:" + space.path
  }

  /// Returns the details of the choice `index` of `choices(in: space)`, with what `herdr` shows of the space: its
  /// overview for the root, else the repository's details with its terminals and notes.
  public static func details(of space: Space, choice index: Int, herdr: SpaceHerdr?, git: Git = runGit) -> String {
    guard index > 0, space.config.repositories.indices.contains(index - 1) else {
      return rootDetails(of: space, herdr: herdr, git: git)
    }
    let repository = space.config.repositories[index - 1]
    let path = space.path + "/" + repository.path
    let branch = branch(of: repository, path: path, git: git)
    let pr = pullRequest(of: repository, branch: branch, in: space.config.prs)
    var text = details(of: repository, path: path, branch: branch, pr: pr, git: git)
    let members = (herdr?.members(of: space) ?? []).filter { inside($0, path) }
    if !members.isEmpty {
      text += "\n\nTerminals:\n" + members.map { "  ▸ " + $0.line }.joined(separator: "\n")
    }
    return withNotes(details: text, herdr?.blocks(of: space, directory: path) ?? [])
  }

  private static func branch(of repository: SpaceRepository, path: String, git: Git) -> String? {
    return git(["branch", "--show-current"], path).flatMap { $0.isEmpty ? nil : $0 } ?? repository.branch
  }

  static func inside(_ member: SpaceHerdr.Member, _ directory: String) -> Bool {
    guard let path = member.terminal.directory else {
      return false
    }
    return path == directory || path.hasPrefix(directory + "/")
  }

  /// Returns the details of `keys`, the cached ones first, marked as updating, while `prepare` (e.g. reading the Herdr
  /// notes) then `compute` work out the fresh ones in the background, each cached as it arrives.
  public static func load<Context: Sendable>(
    keys: [String], cache: SpaceCdCache, prepare: @escaping @Sendable () -> Context,
    compute: @escaping @Sendable (Context, Int) -> String
  ) -> PickerDetails {
    let details = PickerDetails(
      keys.map { key in
        let cached = cache.entry(key)
        return PickerDetails.Entry(text: cached?.text ?? "", updated: cached?.updated, updating: true)
      })
    DispatchQueue.global(qos: .userInitiated).async {
      let context = prepare()
      DispatchQueue.concurrentPerform(iterations: keys.count) { index in
        let text = compute(context, index)
        let now = Date()
        cache.store(keys[index], text: text, updated: now)
        details.set(index, text: text, updated: now)
      }
    }
    return details
  }

  /// Returns the details of `keys`, starting from those cached; each one is computed in the background (`compute`)
  /// only once the picker shows it, then cached.
  public static func loadOnDemand(
    keys: [String], cache: SpaceCdCache, compute: @escaping @Sendable (Int) -> String
  ) -> PickerDetails {
    let entries = keys.map { key in
      let cached = cache.entry(key)
      return PickerDetails.Entry(text: cached?.text ?? "", updated: cached?.updated, updating: true)
    }
    let box = DetailsBox()
    let details = PickerDetails(entries) { index in
      DispatchQueue.global(qos: .userInitiated).async {
        let text = compute(index)
        let now = Date()
        cache.store(keys[index], text: text, updated: now)
        box.details?.set(index, text: text, updated: now)
      }
    }
    box.details = details
    return details
  }

  /// Holds the details their own requests fill, set once they exist.
  private final class DetailsBox: @unchecked Sendable {
    weak var details: PickerDetails?
  }

  /// Returns `details` with every note of `blocks` under it.
  static func withNotes(details: String, _ blocks: [SpaceHerdr.Block]) -> String {
    return blocks.isEmpty ? details : details + "\n\nNotes:\n" + SpaceHerdr.text(blocks)
  }

  /// Returns the overview of a space: its directory and tickets, each repository on a line (branch and tracking, PR, changes,
  /// last commit) with the Herdr terminals in it under it, the terminals in no repository, the PRs of no repository's branch, and
  /// the notes.
  public static func rootDetails(of space: Space, herdr: SpaceHerdr? = nil, git: Git = runGit) -> String {
    var lines = ["Directory: " + Paths.abbreviate(space.root)]
    for task in space.config.tasks {
      let status = task.status.map { " [\($0)]" } ?? ""
      lines.append("Ticket: " + task.key + status + (task.title.map { ": " + $0 } ?? ""))
    }
    var members = herdr?.members(of: space) ?? []
    var shownPRs: Set<String> = []
    if !space.config.repositories.isEmpty {
      lines.append("")
      lines.append("Repositories (\(space.config.repositories.count)):")
    }
    for repository in space.config.repositories {
      let path = space.path + "/" + repository.path
      let branch = branch(of: repository, path: path, git: git)
      let pr = pullRequest(of: repository, branch: branch, in: space.config.prs)
      pr.map { shownPRs.insert($0.url) }
      lines.append("  " + summary(of: repository, path: path, branch: branch, pr: pr, git: git))
      lines += members.filter { inside($0, path) }.map { "      ▸ " + $0.line }
      members.removeAll { inside($0, path) }
    }
    if !members.isEmpty {
      lines.append("")
      lines.append("Other terminals:")
      lines += members.map { "  ▸ " + $0.line }
    }
    let otherPRs = space.config.prs.filter { !shownPRs.contains($0.url) }
    if !otherPRs.isEmpty {
      lines.append("")
      lines.append("Other PRs:")
      lines += otherPRs.map { "  " + (SpaceReview.reference($0.url).map { $0.repository + " " } ?? "") + describe($0) }
    }
    return withNotes(details: lines.joined(separator: "\n"), herdr?.blocks(of: space) ?? [])
  }

  /// Returns a repository's line in the overview, e.g. `api  ⎇ feat/x [ahead 1] · #12 open · 2 changes · 3 h ago`.
  static func summary(of repository: SpaceRepository, path: String, branch: String?, pr: SpacePullRequest?, git: Git)
    -> String
  {
    let status = git(["status", "--short", "--branch"], path)?.components(separatedBy: "\n") ?? []
    let named = status.first.flatMap {
      $0.hasPrefix("## ") ? $0.dropFirst(3).components(separatedBy: "...").first : nil
    }
    var tracking = branch ?? named?.components(separatedBy: " ").first ?? "unknown"
    if let first = status.first, let range = first.range(of: #"\[[^\]]+\]$"#, options: .regularExpression) {
      tracking += " " + first[range]
    }
    var parts = [repository.path + "  ⎇ " + tracking]
    if let pr {
      parts.append(
        (SpaceReview.reference(pr.url).map { "#\($0.number)" } ?? pr.url) + (pr.state.map { " " + $0 } ?? ""))
    }
    let changes = status.dropFirst().filter { !$0.isEmpty }.count
    parts.append(
      status.isEmpty ? "not a repository" : changes == 0 ? "clean" : "\(changes) change\(changes == 1 ? "" : "s")")
    if let age = git(["log", "-1", "--format=%cr"], path), !age.isEmpty {
      parts.append(age)
    }
    return parts.joined(separator: " · ")
  }

  /// Returns the details of a worktree: its directory, branch and tracking, PR, last commit and uncommitted changes.
  static func details(of repository: SpaceRepository, path: String, branch: String?, pr: SpacePullRequest?, git: Git)
    -> String
  {
    var lines = ["Directory: " + Paths.abbreviate(path), "Repository: " + repository.repository]
    let status = git(["status", "--short", "--branch"], path)?.components(separatedBy: "\n") ?? []
    let tracking = status.first.map { $0.replacingOccurrences(of: "## ", with: "") }
    lines.append("Branch: " + (tracking ?? branch ?? "unknown"))
    if let pr {
      lines.append("PR: " + describe(pr))
      lines.append("    " + pr.url)
    }
    if let ticket = repository.ticket {
      lines.append("Ticket: " + ticket)
    }
    if let commit = git(["log", "-1", "--format=%h %s (%cr, %an)"], path), !commit.isEmpty {
      lines.append("Last commit: " + commit)
    }
    let changes = status.dropFirst().filter { !$0.isEmpty }
    lines.append(changes.isEmpty ? "Clean" : "Changes (\(changes.count)):")
    lines += changes.map { "  " + $0 }
    return lines.joined(separator: "\n")
  }

  /// Returns the PR of `repository` on `branch`, else its only PR when sync has not read its branch yet.
  static func pullRequest(of repository: SpaceRepository, branch: String?, in prs: [SpacePullRequest])
    -> SpacePullRequest?
  {
    let name = (repository.repository as NSString).lastPathComponent.lowercased()
    let ofRepository = prs.filter { SpaceReview.reference($0.url)?.repository.lowercased() == name }
    if let branch, let match = ofRepository.first(where: { $0.branch == branch }) {
      return match
    }
    return ofRepository.count == 1 && ofRepository[0].branch == nil ? ofRepository[0] : nil
  }

  /// Returns e.g. `#12 open: Fix the login`.
  static func describe(_ pr: SpacePullRequest) -> String {
    var text = SpaceReview.reference(pr.url).map { "#\($0.number)" } ?? pr.url
    if let state = pr.state {
      text += " " + state
    }
    if let title = pr.title, !title.isEmpty {
      text += ": " + title
    }
    return text
  }

  /// Runs git with `arguments` in `directory`, nil when it fails, e.g. not a repository.
  public static func runGit(_ arguments: [String], _ directory: String) -> String? {
    return try? SpaceGit.git(arguments, in: directory)
  }
}

/// The last details `space cd` computed, by directory, in the `space_cd` table of the `NailgunStore`: shown while fresh
/// ones are computed. Safe to use from any thread; each change is written at once, the entries of gone directories
/// dropped.
public final class SpaceCdCache: @unchecked Sendable {
  public struct Entry: Codable, Equatable, Sendable {
    public var text: String
    public var updated: Date
  }

  /// The JSON file it was kept in before the store, imported once.
  static let legacyPath = Paths.expand("~/.local/share/nailgun/space-cd.json")

  private static let schema = """
    CREATE TABLE IF NOT EXISTS space_cd (
      key TEXT PRIMARY KEY,
      text TEXT NOT NULL,
      updated REAL NOT NULL
    )
    """

  private let store: NailgunStore?
  private let lock = NSLock()
  private var entries: [String: Entry]

  /// Returns the cache of the store at `path`, empty when missing or unreadable.
  public init(path: String = NailgunStore.defaultPath) {
    store = try? NailgunStore(path: path)
    try? store?.connection.script(Self.schema)
    entries = Self.read(store)
    if entries.isEmpty, store?.importsLegacy == true, let legacy = Self.legacy(Self.legacyPath) {
      entries = legacy
      try? store?.connection.transaction {
        for (key, entry) in legacy {
          try write(key, entry)
        }
      }
      try? FileManager.default.moveItem(atPath: Self.legacyPath, toPath: Self.legacyPath + ".migrated")
    }
  }

  private static func read(_ store: NailgunStore?) -> [String: Entry] {
    let rows = (try? store?.connection.query("SELECT key, text, updated FROM space_cd")) ?? []
    var entries: [String: Entry] = [:]
    for row in rows {
      if let key = row[0].text, let text = row[1].text, let updated = row[2].double {
        entries[key] = Entry(text: text, updated: Date(timeIntervalSince1970: updated))
      }
    }
    return entries
  }

  private static func legacy(_ path: String) -> [String: Entry]? {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return FileManager.default.contents(atPath: path).flatMap { try? decoder.decode([String: Entry].self, from: $0) }
  }

  private func write(_ key: String, _ entry: Entry) throws {
    try store?.connection.execute(
      "INSERT OR REPLACE INTO space_cd (key, text, updated) VALUES (?, ?, ?)",
      [.text(key), .text(entry.text), .real(entry.updated.timeIntervalSince1970)])
  }

  /// Returns the cached details of `key`.
  public func entry(_ key: String) -> Entry? {
    return lock.withLock { entries[key] }
  }

  /// How many days the details of a key not a directory (a PR's, a ticket's) are kept.
  static let urlDays: Double = 30

  /// Caches `text` for `key`, computed at `updated`, and writes it, ignoring a failure: it is only a cache. The
  /// entries of gone directories are dropped, and those of other keys (URLs) older than `urlDays`.
  public func store(_ key: String, text: String, updated: Date) {
    lock.withLock {
      let entry = Entry(text: text, updated: updated)
      entries[key] = entry
      let oldest = updated.addingTimeInterval(-Self.urlDays * 86_400)
      let dropped = entries.filter { key, entry in
        guard key.hasPrefix("/") || key.hasPrefix("root:") else {
          return entry.updated <= oldest
        }
        return !FileManager.default.fileExists(atPath: key.hasPrefix("root:") ? String(key.dropFirst(5)) : key)
      }.keys
      for key in dropped {
        entries[key] = nil
      }
      try? store?.connection.transaction {
        try write(key, entry)
        for key in dropped {
          try store?.connection.execute("DELETE FROM space_cd WHERE key = ?", [.text(key)])
        }
      }
    }
  }
}
