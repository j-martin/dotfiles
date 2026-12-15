import Foundation

/// The folders `space cd` offers in a space: its root first, then each repo with its branch and the PR of that branch,
/// each with the details the picker shows under the list.
public enum SpaceCd {
  /// A folder to go to, its row in the picker and its details.
  public struct Choice: Equatable, Sendable {
    public var label: String
    public var path: String
    public var details: String
  }

  /// Runs git with the arguments in the folder, returning its output, nil when it fails.
  public typealias Git = ([String], String) -> String?

  /// Returns the root of `space`, then its repos, each repo's branch read with `git`, else the one `space.yaml`
  /// recorded, with the `notes` of the space and of each repo's panes.
  public static func choices(in space: Space, notes: SpaceNotes? = nil, git: Git = runGit) -> [Choice] {
    let root = Choice(
      label: withNotes("⏎ \(space.displayName) (the space root)", notes?.blocks(of: space) ?? []), path: space.root,
      details: rootDetails(of: space, notes: notes))
    let repos = space.config.repos.map { repo in
      let path = space.path + "/" + repo.path
      let current = git(["branch", "--show-current"], path).flatMap { $0.isEmpty ? nil : $0 }
      let branch = current ?? repo.branch
      let pr = pullRequest(of: repo, branch: branch, in: space.config.prs)
      let blocks = notes?.blocks(of: space, folder: path) ?? []
      var label = withNotes(repo.path, blocks)
      if let branch {
        label += "  ⎇ " + branch
      }
      if let pr {
        label += "  " + describe(pr)
      }
      let details = details(of: repo, path: path, branch: branch, pr: pr, git: git)
      return Choice(label: label, path: path, details: withNotes(details: details, blocks))
    }
    return [root] + repos
  }

  /// Returns the row of `space` in the space picker: its `label` and the short form of its notes.
  public static func spaceLabel(_ label: String, of space: Space, notes: SpaceNotes?) -> String {
    return withNotes(label, notes?.blocks(of: space) ?? [])
  }

  /// Returns `label` with the short form of `blocks` after it, e.g. `api  📝 Fix the flaky test +1`.
  static func withNotes(_ label: String, _ blocks: [SpaceNotes.Block]) -> String {
    return blocks.isEmpty ? label : label + "  📝 " + SpaceNotes.short(blocks)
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
