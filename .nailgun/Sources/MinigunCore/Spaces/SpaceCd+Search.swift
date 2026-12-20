import Foundation

/// Searching `space cd` (`cs` / `hyper+s`) by pasted PR URL or Jira ticket: normalizes pasted URLs, provides
/// per-row search terms (tickets, PR references, repository names and branches), and resolves a PR URL or Jira ticket
/// directly to its space and matching repository.
extension SpaceCd {
  /// Returns whether `query` is a pasted GitHub PR URL or a Jira ticket key or URL, which also shows the search-only
  /// rows of a picker (`PickerTab.searchOnlyFrom`), e.g. every space's repositories.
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

  /// A repository of a space as a search-only row of the `space cd` pickers: its space, its choice in `choices(in:)`, its
  /// label and search terms.
  public struct RepositoryRow: Equatable, Sendable {
    public var space: Space
    public var choice: Int
    public var label: String
    public var terms: String
  }

  /// Returns the repositories of `spaces` as rows, those of the space at `excluding` left out, so a pasted PR URL or ticket
  /// finds its repository whichever space the picker is in.
  public static func repositoryRows(of spaces: [Space], excluding: String? = nil) -> [RepositoryRow] {
    return spaces.filter { $0.path != excluding }.flatMap { space in
      let terms = searchTerms(forChoicesIn: space)
      return choices(in: space).indices.dropFirst().map { choice in
        RepositoryRow(
          space: space, choice: choice, label: space.displayName + " › " + choices(in: space)[choice].label,
          terms: terms[choice])
      }
    }
  }

  /// Returns the canonical search token when `query` is a GitHub PR URL (`<owner>/<repository>#<number>`) or a Jira ticket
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

  /// Extra searchable text for a space row: its tickets, PR references (`<owner>/<repository>#<number>`), and repository names,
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
    for repository in space.config.repositories {
      terms.append(repository.repository)
      terms.append(repository.path)
      if let branch = repository.branch, !branch.isEmpty {
        terms.append(branch)
      }
    }
    return terms.joined(separator: " ")
  }

  /// Extra searchable text for each choice of `choices(in: space)`: empty for the root row, and for each repository its
  /// `<org>/<repository>`, branch and matching PR references.
  public static func searchTerms(forChoicesIn space: Space) -> [String] {
    return [""]
      + space.config.repositories.map { repository in
        var terms = [repository.repository]
        if let branch = repository.branch, !branch.isEmpty {
          terms.append(branch)
        }
        for pr in pullRequests(of: repository, in: space) {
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

  /// Returns the choice index (`1...`, a repository in `choices(in: space)`) uniquely matching a pasted PR URL or Jira
  /// ticket `query`, nil when none or several repositories match.
  public static func matchingChoice(for query: String, in space: Space) -> Int? {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if let reference = SpaceReview.reference(trimmed) {
      let matches = space.config.repositories.enumerated().compactMap { index, repository -> Int? in
        let matched = pullRequests(of: repository, in: space).contains {
          SpaceReview.reference($0.url)?.isSamePullRequest(as: reference) == true
        }
        return matched ? index + 1 : nil
      }
      return matches.count == 1 ? matches[0] : nil
    }
    if let ticket = SpaceIntake.ticket(of: trimmed) {
      let needle = ticket.lowercased()
      let matches = space.config.repositories.enumerated().compactMap { index, repository -> Int? in
        let inBranch = repository.branch?.lowercased().contains(needle) == true
        let inPath = repository.path.lowercased().contains(needle)
        return (inBranch || inPath) ? index + 1 : nil
      }
      return matches.count == 1 ? matches[0] : nil
    }
    return nil
  }

  /// Resolves a CLI argument `input` (space name, PR URL, or Jira ticket key/URL) against `store` to its space and,
  /// when `input` uniquely identifies a repository in that space, its choice index.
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

  /// Returns the PRs of `space` that belong to `repository`: by branch, by checked-out PR directory suffix (`-<number>`), or
  /// as the only worktree of that repository in `space`.
  private static func pullRequests(of repository: SpaceRepository, in space: Space) -> [SpacePullRequest] {
    let repositoryKey = repository.repository.lowercased()
    let repositoryBase = (repository.repository as NSString).lastPathComponent.lowercased()
    let sameRepositoryCount = space.config.repositories.filter { $0.repository.lowercased() == repositoryKey }.count
    return space.config.prs.filter { pr in
      guard let reference = SpaceReview.reference(pr.url) else {
        return false
      }
      let matchesRepository =
        reference.name.lowercased() == repositoryKey || reference.repository.lowercased() == repositoryBase
      guard matchesRepository else {
        return false
      }
      if let branch = repository.branch, !branch.isEmpty, let prBranch = pr.branch, !prBranch.isEmpty {
        return prBranch == branch
      }
      if repository.path.lowercased().hasSuffix("-\(reference.number)") {
        return true
      }
      return sameRepositoryCount == 1
    }
  }
}
