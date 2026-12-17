import Foundation

/// Searching `space cd` (`cs` / `hyper+s`) by pasted PR URL or Jira ticket: normalizes pasted URLs, provides
/// per-row search terms (tickets, PR references, repo names and branches), and resolves a PR URL or Jira ticket
/// directly to its space and matching repo.
extension SpaceCd {
  /// Returns whether `query` is a pasted GitHub PR URL or a Jira ticket key or URL, which also shows the search-only
  /// rows of a picker (`PickerTab.searchOnlyFrom`), e.g. every space's repos.
  public static func isReference(_ query: String) -> Bool {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return SpaceReview.reference(trimmed) != nil || SpaceIntake.ticket(of: trimmed) != nil
  }

  /// Returns whether a picker lists its item `index` for `query`: always before `searchOnlyFrom`, the search-only
  /// items from there only for a pasted PR URL or ticket.
  public static func lists(_ index: Int, searchOnlyFrom: Int?, query: String) -> Bool {
    guard let searchOnlyFrom, index >= searchOnlyFrom else {
      return true
    }
    return isReference(query)
  }

  /// A repo of a space as a search-only row of the `space cd` pickers: its space, its choice in `choices(in:)`, its
  /// label and search terms.
  public struct RepoRow: Equatable, Sendable {
    public var space: Space
    public var choice: Int
    public var label: String
    public var terms: String
  }

  /// Returns the repos of `spaces` as rows, those of the space at `excluding` left out, so a pasted PR URL or ticket
  /// finds its repo whichever space the picker is in.
  public static func repoRows(of spaces: [Space], excluding: String? = nil) -> [RepoRow] {
    return spaces.filter { $0.path != excluding }.flatMap { space in
      let terms = searchTerms(forChoicesIn: space)
      return choices(in: space).indices.dropFirst().map { choice in
        RepoRow(
          space: space, choice: choice, label: space.displayName + " › " + choices(in: space)[choice].label,
          terms: terms[choice])
      }
    }
  }

  /// Returns the canonical search token when `query` is a GitHub PR URL (`<owner>/<repo>#<number>`) or a Jira ticket
  /// key/URL (`<KEY>`), else `query` unchanged.
  public static func normalizeQuery(_ query: String) -> String {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if let reference = SpaceReview.reference(trimmed) {
      return "\(reference.name)#\(reference.number)"
    }
    if let ticket = SpaceIntake.ticket(of: trimmed) {
      return ticket
    }
    return query
  }

  /// Extra searchable text for a space row: its tickets, PR references (`<owner>/<repo>#<number>`), and repo names,
  /// paths and branches.
  public static func searchTerms(of space: Space) -> String {
    var terms: [String] = space.tickets
    for pr in space.config.prs {
      if let reference = SpaceReview.reference(pr.url) {
        terms.append("\(reference.name)#\(reference.number)")
      } else {
        terms.append(pr.url)
      }
    }
    for repo in space.config.repos {
      terms.append(repo.repo)
      terms.append(repo.path)
      if let branch = repo.branch, !branch.isEmpty {
        terms.append(branch)
      }
    }
    return terms.joined(separator: " ")
  }

  /// Extra searchable text for each choice of `choices(in: space)`: empty for the root row, and for each repo its
  /// `<org>/<repo>`, branch and matching PR references.
  public static func searchTerms(forChoicesIn space: Space) -> [String] {
    return [""]
      + space.config.repos.map { repo in
        var terms = [repo.repo]
        if let branch = repo.branch, !branch.isEmpty {
          terms.append(branch)
        }
        for pr in pullRequests(of: repo, in: space) {
          if let reference = SpaceReview.reference(pr.url) {
            terms.append("\(reference.name)#\(reference.number)")
          } else {
            terms.append(pr.url)
          }
        }
        return terms.joined(separator: " ")
      }
  }

  /// Extra searchable text for a link row so pasted PR URLs and Jira URLs match the PRs and Jira tabs too.
  public static func searchTerms(of link: Link) -> String {
    switch link.kind {
    case .pullRequest:
      return SpaceReview.reference(link.url).map { "\($0.name)#\($0.number)" } ?? link.url
    case .ticket:
      return link.task?.key ?? ""
    case .context:
      return ""
    }
  }

  /// Returns the choice index (`1...`, a repo in `choices(in: space)`) uniquely matching a pasted PR URL or Jira
  /// ticket `query`, nil when none or several repos match.
  public static func matchingChoice(for query: String, in space: Space) -> Int? {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if let reference = SpaceReview.reference(trimmed) {
      let matches = space.config.repos.enumerated().compactMap { index, repo -> Int? in
        let matched = pullRequests(of: repo, in: space).contains {
          SpaceReview.reference($0.url)?.isSamePullRequest(as: reference) == true
        }
        return matched ? index + 1 : nil
      }
      return matches.count == 1 ? matches[0] : nil
    }
    if let ticket = SpaceIntake.ticket(of: trimmed) {
      let needle = ticket.lowercased()
      let matches = space.config.repos.enumerated().compactMap { index, repo -> Int? in
        let inBranch = repo.branch?.lowercased().contains(needle) == true
        let inPath = repo.path.lowercased().contains(needle)
        return (inBranch || inPath) ? index + 1 : nil
      }
      return matches.count == 1 ? matches[0] : nil
    }
    return nil
  }

  /// Resolves a CLI argument `input` (space name, PR URL, or Jira ticket key/URL) against `store` to its space and,
  /// when `input` uniquely identifies a repo in that space, its choice index.
  public static func resolve(_ input: String, in store: SpaceStore) -> (space: Space, choice: Int?)? {
    if let found = store.find(input) {
      return (found, matchingChoice(for: input, in: found))
    }
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if let reference = SpaceReview.reference(trimmed) {
      if let space = store.list().first(where: { space in
        space.config.prs.contains { SpaceReview.reference($0.url)?.isSamePullRequest(as: reference) == true }
      }) {
        return (space, matchingChoice(for: trimmed, in: space))
      }
    }
    if let ticket = SpaceIntake.ticket(of: trimmed) {
      let needle = ticket.lowercased()
      if let space = store.list().first(where: { space in
        space.tickets.contains { $0.lowercased() == needle }
      }) {
        return (space, matchingChoice(for: trimmed, in: space))
      }
    }
    return nil
  }

  /// Returns the PRs of `space` that belong to `repo`: by branch, by checked-out PR folder suffix (`-<number>`), or
  /// as the only worktree of that repo in `space`.
  private static func pullRequests(of repo: SpaceRepo, in space: Space) -> [SpacePullRequest] {
    let repoKey = repo.repo.lowercased()
    let repoBase = (repo.repo as NSString).lastPathComponent.lowercased()
    let sameRepoCount = space.config.repos.filter { $0.repo.lowercased() == repoKey }.count
    return space.config.prs.filter { pr in
      guard let reference = SpaceReview.reference(pr.url) else {
        return false
      }
      let matchesRepo = reference.name.lowercased() == repoKey || reference.repo.lowercased() == repoBase
      guard matchesRepo else {
        return false
      }
      if let branch = repo.branch, !branch.isEmpty, let prBranch = pr.branch, !prBranch.isEmpty {
        return prBranch == branch
      }
      if repo.path.lowercased().hasSuffix("-\(reference.number)") {
        return true
      }
      return sameRepoCount == 1
    }
  }
}
