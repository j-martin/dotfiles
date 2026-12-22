import Foundation

/// Where a space stands, from its last sync (tasks and PRs in `space.yaml`) and its activity, what the space pickers
/// mark and the daily upkeep suggests closing.
public enum SpaceStatus: String, Equatable, Sendable, Codable {
  /// Work goes on.
  case active
  /// Every task done and every PR merged or closed: it can be closed (`space rm`).
  case done
  /// Every PR merged or closed but a task not done, e.g. a ticket left in review.
  case prsClosed = "prs-closed"
  /// Not done and untouched for `spaces.staleDays` (`spaces.ephemeralDays` for an ephemeral space).
  case stale
  /// Nothing in it: no repositories, tasks, PRs or contexts, no file of its own and a blank `NOTES.md`, untouched for
  /// `emptyGrace`. It can be closed like a done one.
  case empty
  /// Hidden until something happens (`space snooze`), unless done or empty.
  case snoozed

  /// Seconds a new empty space is left alone, e.g. while its first repository is added or a scratch agent starts.
  public static let emptyGrace: TimeInterval = 3600

  /// The mark the pickers show, nil for an active space.
  public var mark: String? {
    switch self {
    case .active: return nil
    case .done: return "done"
    case .prsClosed: return "PRs closed, ticket open"
    case .stale: return "stale"
    case .empty: return "empty"
    case .snoozed: return "snoozed"
    }
  }

  /// Whether the space can be closed: `space rm --done` offers it and the daily upkeep suggests closing it.
  public var isClosable: Bool {
    return self == .done || self == .empty
  }

  /// Returns the status of `space`, stale when its `lastActivity` is older than `staleDays` before `now`, empty when
  /// it holds nothing (see `holdsFiles`), snoozed while `snoozed` unless done or empty. An undated space (`catchall`,
  /// `dotfiles`) is always active; a review space is done when its PRs are, whatever its tickets.
  public static func of(
    _ space: Space, lastActivity: Date?, staleDays: Int, holdsFiles: Bool = true, now: Date = Date()
  ) -> SpaceStatus {
    let status = unsnoozed(
      space, lastActivity: lastActivity, staleDays: staleDays, holdsFiles: holdsFiles, now: now)
    guard space.config.snoozed != nil, status != .done, status != .empty, space.kind != .undated else {
      return status
    }
    return .snoozed
  }

  private static func unsnoozed(
    _ space: Space, lastActivity: Date?, staleDays: Int, holdsFiles: Bool, now: Date
  ) -> SpaceStatus {
    guard space.kind != .undated else {
      return .active
    }
    let config = space.config
    if !holdsFiles, config.repositories.isEmpty, config.tasks.isEmpty, config.prs.isEmpty, config.contexts.isEmpty,
      (lastActivity ?? .distantPast) < now.addingTimeInterval(-emptyGrace)
    {
      return .empty
    }
    let prs = space.config.prs
    let tasks = space.kind == .review ? [] : space.config.tasks
    let prsClosed = prs.allSatisfy { $0.state == "merged" || $0.state == "closed" }
    let tasksDone = tasks.allSatisfy(\.isDone)
    if !(prs.isEmpty && tasks.isEmpty), prsClosed, tasksDone {
      return .done
    }
    if !prs.isEmpty, prsClosed {
      return .prsClosed
    }
    if let lastActivity, lastActivity < now.addingTimeInterval(-Double(staleDays) * 86400) {
      return .stale
    }
    return .active
  }

  /// Returns the status of `space` with its activity and files read from the disk, see `lastActivity(of:)` and
  /// `holdsFiles(_:)`, stale after `spaces.ephemeralDays` when ephemeral.
  public static func of(_ space: Space, settings: SpacesSettings, now: Date = Date()) -> SpaceStatus {
    return of(
      space, lastActivity: lastActivity(of: space),
      staleDays: space.isEphemeral ? settings.ephemeralDays : settings.staleDays, holdsFiles: holdsFiles(space),
      now: now)
  }

  /// Returns whether `space` with `status` can be closed: done or empty, or ephemeral and stale.
  public static func isClosable(_ space: Space, status: SpaceStatus) -> Bool {
    return status.isClosable || (space.isEphemeral && status == .stale)
  }

  /// Returns the spaces of `spaces` that can be closed (see `isClosable`), the ephemeral ones first.
  public static func closable(_ spaces: [Space], settings: SpacesSettings, now: Date = Date()) -> [Space] {
    let found = spaces.filter { isClosable($0, status: of($0, settings: settings, now: now)) }
    return found.filter(\.isEphemeral) + found.filter { !$0.isEphemeral }
  }

  /// Returns whether `space` holds something of its own: a visible entry besides the generated ones (`space.yaml`,
  /// `AGENTS.md`, `CLAUDE.md`, `contexts/`, ...), e.g. a repository directory or a note, or a `NOTES.md` that is not blank.
  public static func holdsFiles(_ space: Space) -> Bool {
    let entries = (try? FileManager.default.contentsOfDirectory(atPath: space.path)) ?? []
    if entries.contains(where: { !$0.hasPrefix(".") && !SpaceSync.reserved.contains($0) }) {
      return true
    }
    let notes = (try? String(contentsOfFile: space.path + "/" + SpaceAgentsFile.notesName, encoding: .utf8)) ?? ""
    return !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// Returns the last time `space` was worked on: its creation, the latest change of `NOTES.md`, its worktree directories
  /// and their git state (`HEAD`, its log and the index, which commits, checkouts and staging touch); not its directory
  /// or `space.yaml`, which sync rewrites. Nil when none can be read.
  public static func lastActivity(of space: Space) -> Date? {
    let created = (try? FileManager.default.attributesOfItem(atPath: space.path))?[.creationDate] as? Date
    let notes = modified(space.path + "/NOTES.md")
    let repositories = space.config.repositories.map { lastActivity(ofRepository: space.path + "/" + $0.path) }
    return ([notes, created] + repositories).compactMap { $0 }.max()
  }

  /// Returns the last time the worktree `directory` was worked on: the latest change of the directory and of its git
  /// state (`HEAD`, its log and the index). Nil when none can be read.
  public static func lastActivity(ofRepository directory: String) -> Date? {
    var paths = [directory]
    if let gitDirectory = gitDirectory(of: directory) {
      paths += [gitDirectory + "/HEAD", gitDirectory + "/index", gitDirectory + "/logs/HEAD"]
    }
    return paths.compactMap(modified).max()
  }

  /// Returns the label of `space` in a picker: its directory, then its mark when it has one.
  public static func label(of space: Space, status: SpaceStatus) -> String {
    guard let mark = status.mark else {
      return space.directory
    }
    return "\(space.directory)  [\(mark)]"
  }

  /// Returns the git directory of the worktree `directory`, read from its `.git` file (`gitdir: <path>`), or its `.git`
  /// directory for a plain clone.
  static func gitDirectory(of directory: String) -> String? {
    let dotGit = directory + "/.git"
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDirectory) else {
      return nil
    }
    if isDirectory.boolValue {
      return dotGit
    }
    guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8), text.hasPrefix("gitdir:") else {
      return nil
    }
    let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
    return Paths.resolve(path, base: directory)
  }

  private static func modified(_ path: String) -> Date? {
    return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
  }
}
