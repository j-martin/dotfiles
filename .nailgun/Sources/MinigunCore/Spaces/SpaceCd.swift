import Foundation

/// The folders `space cd` offers in a space, its root first, then its repos, listed by name at once; their details
/// (branch, PR, last commit, changes, notes) are computed in the background, starting from the last ones cached.
public enum SpaceCd {
  /// A folder to go to and its row in the picker.
  public struct Choice: Equatable, Sendable {
    public var label: String
    public var path: String
    /// Its key in the cache of the details.
    public var key: String
  }

  /// Runs git with the arguments in the folder, returning its output, nil when it fails.
  public typealias Git = @Sendable ([String], String) -> String?

  /// Returns the root of `space`, then its repos, by name.
  public static func choices(in space: Space) -> [Choice] {
    let root = Choice(label: "⏎ \(space.displayName) (the space root)", path: space.root, key: rootKey(of: space))
    return [root]
      + space.config.repos.map { repo in
        let path = space.path + "/" + repo.path
        return Choice(label: repo.path, path: path, key: path)
      }
  }

  /// The cache key of the details of `space`'s root, shared by the space picker and the root row.
  public static func rootKey(of space: Space) -> String {
    return "root:" + space.path
  }

  /// Returns the details of the choice `index` of `choices(in: space)`, with the `notes` of the Herdr terminals.
  public static func details(of space: Space, choice index: Int, notes: SpaceNotes?, git: Git = runGit) -> String {
    guard index > 0, space.config.repos.indices.contains(index - 1) else {
      return rootDetails(of: space, notes: notes)
    }
    let repo = space.config.repos[index - 1]
    let path = space.path + "/" + repo.path
    let current = git(["branch", "--show-current"], path).flatMap { $0.isEmpty ? nil : $0 }
    let branch = current ?? repo.branch
    let pr = pullRequest(of: repo, branch: branch, in: space.config.prs)
    let text = details(of: repo, path: path, branch: branch, pr: pr, git: git)
    return withNotes(details: text, notes?.blocks(of: space, folder: path) ?? [])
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
        details.set(index, text: text, updated: now)
        cache.store(keys[index], text: text, updated: now)
      }
    }
    return details
  }

  /// Returns `details` with every note of `blocks` under it.
  static func withNotes(details: String, _ blocks: [SpaceNotes.Block]) -> String {
    return blocks.isEmpty ? details : details + "\n\nNotes:\n" + SpaceNotes.text(blocks)
  }

  /// Returns the details of the space root: its folder, tickets, PRs, repos and notes.
  public static func rootDetails(of space: Space, notes: SpaceNotes? = nil) -> String {
    return withNotes(details: rootSummary(of: space), notes?.blocks(of: space) ?? [])
  }

  private static func rootSummary(of space: Space) -> String {
    var lines = ["Folder: " + Paths.abbreviate(space.root)]
    for task in space.config.tasks {
      let status = task.status.map { " [\($0)]" } ?? ""
      lines.append("Ticket: " + task.key + status + (task.title.map { ": " + $0 } ?? ""))
    }
    for pr in space.config.prs {
      lines.append("PR: " + (SpaceReview.reference(pr.url).map { $0.repo + " " } ?? "") + describe(pr))
    }
    lines.append("Repos: \(space.config.repos.count)")
    return lines.joined(separator: "\n")
  }

  /// Returns the details of a worktree: its folder, branch and tracking, PR, last commit and uncommitted changes.
  static func details(of repo: SpaceRepo, path: String, branch: String?, pr: SpacePullRequest?, git: Git) -> String {
    var lines = ["Folder: " + Paths.abbreviate(path), "Repo: " + repo.repo]
    let status = git(["status", "--short", "--branch"], path)?.components(separatedBy: "\n") ?? []
    let tracking = status.first.map { $0.replacingOccurrences(of: "## ", with: "") }
    lines.append("Branch: " + (tracking ?? branch ?? "unknown"))
    if let pr {
      lines.append("PR: " + describe(pr))
      lines.append("    " + pr.url)
    }
    if let ticket = repo.ticket {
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

  /// Returns the PR of `repo` on `branch`, else its only PR when sync has not read its branch yet.
  static func pullRequest(of repo: SpaceRepo, branch: String?, in prs: [SpacePullRequest]) -> SpacePullRequest? {
    let name = (repo.repo as NSString).lastPathComponent.lowercased()
    let ofRepo = prs.filter { SpaceReview.reference($0.url)?.repo.lowercased() == name }
    if let branch, let match = ofRepo.first(where: { $0.branch == branch }) {
      return match
    }
    return ofRepo.count == 1 && ofRepo[0].branch == nil ? ofRepo[0] : nil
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

  /// Runs git with `arguments` in `folder`, nil when it fails, e.g. not a repo.
  public static func runGit(_ arguments: [String], _ folder: String) -> String? {
    return try? SpaceGit.git(arguments, in: folder)
  }
}

/// The last details `space cd` computed, by folder, in `~/.local/share/nailgun/space-cd.json`: shown while fresh ones
/// are computed. Safe to use from any thread; each change is written at once, the entries of gone folders dropped.
public final class SpaceCdCache: @unchecked Sendable {
  public struct Entry: Codable, Equatable, Sendable {
    public var text: String
    public var updated: Date
  }

  public static let defaultPath = Paths.expand("~/.local/share/nailgun/space-cd.json")

  private let path: String
  private let lock = NSLock()
  private var entries: [String: Entry]

  /// Returns the cache at `path`, empty when missing or unreadable.
  public init(path: String = defaultPath) {
    self.path = path
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    entries =
      (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap {
        try? decoder.decode([String: Entry].self, from: $0)
      }
      ?? [:]
  }

  /// Returns the cached details of `key`.
  public func entry(_ key: String) -> Entry? {
    return lock.withLock { entries[key] }
  }

  /// Caches `text` for `key`, computed at `updated`, and writes the cache, ignoring a failure: it is only a cache.
  public func store(_ key: String, text: String, updated: Date) {
    lock.withLock {
      entries[key] = Entry(text: text, updated: updated)
      entries = entries.filter { key, _ in
        FileManager.default.fileExists(atPath: key.hasPrefix("root:") ? String(key.dropFirst(5)) : key)
      }
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      guard let data = try? encoder.encode(entries) else {
        return
      }
      try? FileManager.default.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
  }
}
