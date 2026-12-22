import Foundation

/// What `space merge` does with each pull request of a space, and when the sync reminds to close its tickets.
public enum SpaceMerge {
  /// A pull request as `gh pr view --json state,isDraft,mergeStateStatus` gives it.
  public struct PullRequestState: Decodable, Equatable, Sendable {
    /// `OPEN`, `MERGED` or `CLOSED`.
    public var state: String
    public var isDraft: Bool
    /// e.g. `CLEAN`, `UNSTABLE`, `BLOCKED`, `BEHIND`, `DIRTY` or `UNKNOWN`.
    public var mergeStateStatus: String

    /// Returns a state.
    public init(state: String, isDraft: Bool = false, mergeStateStatus: String) {
      self.state = state
      self.isDraft = isDraft
      self.mergeStateStatus = mergeStateStatus
    }
  }

  /// The merge methods a repository allows, as `gh repo view --json squashMergeAllowed,mergeCommitAllowed,…` gives them.
  public struct Methods: Decodable, Equatable, Sendable {
    public var squashMergeAllowed: Bool
    public var mergeCommitAllowed: Bool
    public var rebaseMergeAllowed: Bool

    /// Returns the methods.
    public init(squashMergeAllowed: Bool, mergeCommitAllowed: Bool, rebaseMergeAllowed: Bool) {
      self.squashMergeAllowed = squashMergeAllowed
      self.mergeCommitAllowed = mergeCommitAllowed
      self.rebaseMergeAllowed = rebaseMergeAllowed
    }

    /// The `gh pr merge` flag of the method used: squash when allowed, else a merge commit, else rebase.
    public var flag: String? {
      return squashMergeAllowed ? "--squash" : mergeCommitAllowed ? "--merge" : rebaseMergeAllowed ? "--rebase" : nil
    }
  }

  /// What is done with a pull request.
  public enum Plan: Equatable, Sendable {
    /// Merged now with the method's flag.
    case merge(String)
    /// Merged by GitHub once its checks and reviews pass (`--auto`).
    case auto(String)
    case skip(String)
  }

  /// The states of `merge` the PR is merged in now: ready, or its checks failing without being required.
  static let mergeableNow: Set<String> = ["CLEAN", "UNSTABLE", "HAS_HOOKS"]

  /// Returns what is done with the pull request in `state` of a repository allowing `methods`.
  public static func plan(_ state: PullRequestState, methods: Methods?) -> Plan {
    switch state.state {
    case "MERGED": return .skip("already merged")
    case "CLOSED": return .skip("closed")
    default: break
    }
    if state.isDraft {
      return .skip("a draft")
    }
    guard let flag = methods?.flag else {
      return .skip("its repository allows no merge method")
    }
    if state.mergeStateStatus == "DIRTY" {
      return .skip("it has conflicts")
    }
    return mergeableNow.contains(state.mergeStateStatus) ? .merge(flag) : .auto(flag)
  }

  /// Returns whether `pr` is still open, a draft included, as the sync last read it.
  public static func isOpen(_ pr: SpacePullRequest) -> Bool {
    return pr.state == nil || pr.state == "open" || pr.state == "draft"
  }

  /// Returns whether every PR of `prs` is merged or closed, at least one merged.
  public static func allMerged(_ prs: [SpacePullRequest]) -> Bool {
    return !prs.contains(where: isOpen) && prs.contains { $0.state == "merged" }
  }

  /// The choices `space rm` offers when PRs of the space are still open.
  public static let openChoices = ["Merge them first (space merge)", "Remove it anyway, leaving them open", "Abort"]

  /// The answers `space rm --pick` offers about the open PRs of one of the spaces picked.
  public static let pickedOpenChoices = [
    "Merge them first (space merge)", "Remove it anyway, leaving them open", "Keep this space",
  ]

  /// Asks about the open PRs of each of `spaces`, as `space rm` does, `merge` merging those of a space (`space merge`,
  /// which then offers to remove it); a merge failing is reported through `report`. Returns the spaces to remove now:
  /// those without open PRs and those removed anyway.
  public static func askAboutOpen(
    _ spaces: [Space], prompter: Prompter, merge: (Space) throws -> Void, report: (String) -> Void
  ) throws -> [Space] {
    var removed: [Space] = []
    for space in spaces {
      guard let question = openQuestion(space) else {
        removed.append(space)
        continue
      }
      switch try prompter.pickOne(question, items: pickedOpenChoices) {
      case 0:
        do {
          try merge(space)
        } catch {
          report("Could not merge the PRs of \(space.displayName): \(error)")
        }
      case 1: removed.append(space)
      default: report("Kept \(space.directory)")
      }
    }
    return removed
  }

  /// Returns the question `space rm` asks about the PRs of `space` still open, nil when none is.
  public static func openQuestion(_ space: Space) -> String? {
    let open = space.config.prs.filter(isOpen)
    guard !open.isEmpty else {
      return nil
    }
    let names = open.map { pr in
      SpaceReview.reference(pr.url).map { "\($0.repository)#\($0.number)" + (pr.state == "draft" ? " (draft)" : "") }
        ?? pr.url
    }
    return "\(open.count) PR(s) of \(space.displayName) still open: \(names.joined(separator: ", "))"
  }

  /// Returns the wake reminding to close the tickets of the space in `directory`, at `date`: its last open PR got merged
  /// (`before` had one open, `after` none, one merged) while some of its `tasks` are not done, linking the PRs just
  /// merged and giving the command removing it; nil otherwise.
  public static func mergedReminder(
    before: [SpacePullRequest], after: [SpacePullRequest], tasks: [SpaceTask], directory: String, at date: Date = Date()
  ) -> SpaceWake? {
    let open = tasks.filter { $0.done != true }
    guard before.contains(where: isOpen), allMerged(after), !open.isEmpty else {
      return nil
    }
    let wasOpen = Set(before.filter(isOpen).map(\.url))
    let merged = after.filter { $0.state == "merged" && wasOpen.contains($0.url) }.map(\.url)
    let names = merged.map { url in SpaceReview.reference(url).map { "\($0.repository)#\($0.number)" } ?? url }
    let statuses = open.map { "\($0.key) is \($0.status ?? "open")" }.joined(separator: ", ")
    let which = names.isEmpty ? "" : " (\(names.joined(separator: ", ")))"
    return SpaceWake(
      at: date, reason: "its PRs are merged\(which), \(statuses): close it with nailgun-core space rm \(directory)",
      links: merged)
  }
}
