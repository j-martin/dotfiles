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

  /// The merge methods a repo allows, as `gh repo view --json squashMergeAllowed,mergeCommitAllowed,…` gives them.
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

  /// Returns what is done with the pull request in `state` of a repo allowing `methods`.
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
      return .skip("its repo allows no merge method")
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

  /// Returns the question `space rm` asks about the PRs of `space` still open, nil when none is.
  public static func openQuestion(_ space: Space) -> String? {
    let open = space.config.prs.filter(isOpen)
    guard !open.isEmpty else {
      return nil
    }
    let names = open.map { pr in
      SpaceReview.reference(pr.url).map { "\($0.repo)#\($0.number)" + (pr.state == "draft" ? " (draft)" : "") }
        ?? pr.url
    }
    return "\(open.count) PR(s) of \(space.displayName) still open: \(names.joined(separator: ", "))"
  }

  /// Returns the wake reminding to close the tickets of the space in `folder`, at `date`: its last open PR got merged
  /// (`before` had one open, `after` none, one merged) while some of its `tasks` are not done, linking the PRs just
  /// merged and giving the command removing it; nil otherwise.
  public static func mergedReminder(
    before: [SpacePullRequest], after: [SpacePullRequest], tasks: [SpaceTask], folder: String, at date: Date = Date()
  ) -> SpaceWake? {
    let open = tasks.filter { $0.done != true }
    guard before.contains(where: isOpen), allMerged(after), !open.isEmpty else {
      return nil
    }
    let wasOpen = Set(before.filter(isOpen).map(\.url))
    let merged = after.filter { $0.state == "merged" && wasOpen.contains($0.url) }.map(\.url)
    let names = merged.map { url in SpaceReview.reference(url).map { "\($0.repo)#\($0.number)" } ?? url }
    let statuses = open.map { "\($0.key) is \($0.status ?? "open")" }.joined(separator: ", ")
    let which = names.isEmpty ? "" : " (\(names.joined(separator: ", ")))"
    return SpaceWake(
      at: date, reason: "its PRs are merged\(which), \(statuses): close it with minigun space rm \(folder)",
      links: merged)
  }
}
