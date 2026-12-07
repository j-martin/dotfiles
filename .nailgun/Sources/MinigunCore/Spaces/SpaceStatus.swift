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
  /// Not done and untouched for `spaces.staleDays`.
  case stale

  /// The mark the pickers show, nil for an active space.
  public var mark: String? {
    switch self {
    case .active: return nil
    case .done: return "done"
    case .prsClosed: return "PRs closed, ticket open"
    case .stale: return "stale"
    }
  }

  /// Returns the status of `space`, stale when its `lastActivity` is older than `staleDays` before `now`. An undated
  /// space (`catchall`, `dotfiles`) is always active; a review space is done when its PRs are, whatever its tickets.
  public static func of(_ space: Space, lastActivity: Date?, staleDays: Int, now: Date = Date()) -> SpaceStatus {
    guard space.kind != .undated else {
      return .active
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

  /// Returns the status of `space` with its activity read from the disk, see `lastActivity(of:)`.
  public static func of(_ space: Space, settings: SpacesSettings, now: Date = Date()) -> SpaceStatus {
    return of(space, lastActivity: lastActivity(of: space), staleDays: settings.staleDays, now: now)
  }

  /// Returns the last time `space` was worked on: its creation, the latest change of `NOTES.md`, its worktree folders
  /// and their git state (`HEAD`, its log and the index, which commits, checkouts and staging touch); not its folder
  /// or `space.yaml`, which sync rewrites. Nil when none can be read.
  public static func lastActivity(of space: Space) -> Date? {
    let created = (try? FileManager.default.attributesOfItem(atPath: space.path))?[.creationDate] as? Date
    var paths = [space.path + "/NOTES.md"]
    for repo in space.config.repos where repo.kind == .worktree {
      let folder = space.path + "/" + repo.path
      paths.append(folder)
      if let gitDirectory = gitDirectory(of: folder) {
        paths += [gitDirectory + "/HEAD", gitDirectory + "/index", gitDirectory + "/logs/HEAD"]
      }
    }
    return (paths.compactMap(modified) + [created].compactMap { $0 }).max()
  }

  /// Returns the label of `space` in a picker: its folder, then its mark when it has one.
  public static func label(of space: Space, status: SpaceStatus) -> String {
    guard let mark = status.mark else {
      return space.folder
    }
    return "\(space.folder)  [\(mark)]"
  }

  /// Returns the git folder of the worktree `folder`, read from its `.git` file (`gitdir: <path>`), or its `.git`
  /// folder for a plain clone.
  static func gitDirectory(of folder: String) -> String? {
    let dotGit = folder + "/.git"
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isFolder) else {
      return nil
    }
    if isFolder.boolValue {
      return dotGit
    }
    guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8), text.hasPrefix("gitdir:") else {
      return nil
    }
    let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
    return Paths.resolve(path, base: folder)
  }

  private static func modified(_ path: String) -> Date? {
    return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
  }
}
