import Foundation

/// A review of a pull request, the latest one of its author.
public struct PullRequestReview: Equatable, Sendable {
  /// `APPROVED`, `CHANGES_REQUESTED`, `COMMENTED`, `DISMISSED` or `PENDING`.
  public var state: String
  /// Login of the author, empty for a deleted user.
  public var author: String
  public var isBot: Bool

  public init(state: String, author: String, isBot: Bool = false) {
    self.state = state
    self.author = author
    self.isBot = isBot
  }
}

/// An open pull request of the user, with its review decision and latest reviews.
public struct OwnPullRequest: Equatable, Sendable {
  public var pullRequest: PullRequest
  public var isDraft: Bool
  /// `APPROVED`, `CHANGES_REQUESTED` or `REVIEW_REQUIRED`, nil when the branch requires no review.
  public var reviewDecision: String?
  public var reviews: [PullRequestReview]

  public init(pullRequest: PullRequest, isDraft: Bool, reviewDecision: String?, reviews: [PullRequestReview]) {
    self.pullRequest = pullRequest
    self.isDraft = isDraft
    self.reviewDecision = reviewDecision
    self.reviews = reviews
  }
}

/// Plans the Reminders changes of the user's own open pull requests, synced by `nailgun sync github-reviews`: a
/// "Merge" reminder once approved, an "Address the review" one once reviewed without approval, each created once and
/// completed when the pull request is merged or closed, or moves on to the other action.
public enum GitHubOwnPullRequests {
  /// What the user has to do on a pull request.
  public enum Action: String, Equatable, Sendable {
    case merge
    case address
  }

  /// Starts the note of every reminder of the user's pull requests, followed by its URL and action.
  public static let marker = "github-pr-reminders"
  /// Pull requests searched at most, and reviews read at most for each.
  static let searchLimit = 50
  static let reviewLimit = 30

  nonisolated(unsafe) private static let noteID =
    #/^github-pr-reminders <(https://github\.com/[^/\t\n\f\r ]+/[^/\t\n\f\r ]+/pull/[0-9]+)> (merge|address)$/#

  /// The GraphQL query of the pull requests matching `$q` with their review decision and latest reviews.
  public static let query = """
    query($q: String!) {
      search(query: $q, type: ISSUE, first: \(searchLimit)) {
        nodes {
          ... on PullRequest {
            url title number isDraft reviewDecision
            repository { nameWithOwner }
            author { login }
            latestReviews(first: \(reviewLimit)) { nodes { state author { login __typename } } }
          }
        }
      }
    }
    """

  /// Returns the reminders query of the reminders of the user's pull requests in `list`, the default list when empty.
  public static func reminderQuery(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the search query of the user's open pull requests, excluding the repositories of `ignoredRepositories`,
  /// comma separated `owner/name`.
  public static func searchQuery(ignoredRepositories: String) -> String {
    return
      (["is:pr", "is:open", "archived:false", "author:@me"]
      + GitHubReviews.ignoredRepositoriesQualifiers(ignoredRepositories)).joined(separator: " ")
  }

  /// Returns the pull requests of an answer to `query`.
  public static func decode(_ data: Data) throws -> [OwnPullRequest] {
    return try JSONDecoder().decode(Answer.self, from: data).data.search.nodes.compactMap(\.pullRequest)
  }

  /// Returns what the user has to do on `pullRequest`: merge it once approved and not a draft, address the review
  /// when someone other than a bot requested changes or commented, nil otherwise.
  public static func action(_ pullRequest: OwnPullRequest) -> Action? {
    let author = pullRequest.pullRequest.author.login
    let reviews = pullRequest.reviews.filter {
      !$0.isBot && $0.author.caseInsensitiveCompare(author) != .orderedSame
    }
    let approved =
      pullRequest.reviewDecision.map { $0 == "APPROVED" }
      ?? (reviews.contains { $0.state == "APPROVED" } && !reviews.contains { $0.state == "CHANGES_REQUESTED" })
    if approved {
      return pullRequest.isDraft ? nil : .merge
    }
    if pullRequest.reviewDecision == "CHANGES_REQUESTED"
      || reviews.contains(where: { $0.state == "CHANGES_REQUESTED" || $0.state == "COMMENTED" })
    {
      return .address
    }
    return nil
  }

  /// Returns the pull request URL and the action following the marker on the first line of the note, nil when there
  /// is none.
  public static func noteKey(_ body: String) -> (url: String, action: Action)? {
    let line = body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    guard let match = line.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: noteID),
      let action = Action(rawValue: String(match.2))
    else {
      return nil
    }
    return (String(match.1), action)
  }

  /// Returns the reminders to create for the actions of `pullRequests` that have none yet, completed ones included so
  /// a reminder is never created twice, and to complete for the actions no longer to do, the pull request being
  /// merged, closed or on another action, in the order of `reminders`.
  public static func plan(pullRequests: [OwnPullRequest], reminders: [ReminderItem]) -> ReminderChanges {
    var current: [String: Action] = [:]
    var create: [NewReminder] = []
    var known: Set<String> = []
    for reminder in reminders {
      if let key = noteKey(reminder.body) {
        known.insert(key.url + " " + key.action.rawValue)
      }
    }
    for pullRequest in pullRequests {
      guard let action = action(pullRequest), current[pullRequest.pullRequest.url] == nil else {
        continue
      }
      current[pullRequest.pullRequest.url] = action
      if known.insert(pullRequest.pullRequest.url + " " + action.rawValue).inserted {
        create.append(newReminder(pullRequest.pullRequest, action: action))
      }
    }
    let complete = reminders.filter { reminder in
      guard !reminder.completed, let key = noteKey(reminder.body) else {
        return false
      }
      return current[key.url] != key.action
    }.map { ReminderUpdate(id: $0.id) }
    return ReminderChanges(create: create, complete: complete)
  }

  /// Returns the reminder of `action` on `pullRequest`.
  static func newReminder(_ pullRequest: PullRequest, action: Action) -> NewReminder {
    let name = "\(pullRequest.repository.nameWithOwner)#\(pullRequest.number): \(pullRequest.title)"
    let title =
      switch action {
      case .merge: "🚀 Merge \(name)"
      case .address: "✏️ Address the review on \(name)"
      }
    return NewReminder(
      title: title + " " + GitHubReviews.tag, notes: "\(marker) <\(pullRequest.url)> \(action.rawValue)")
  }

  // MARK: GraphQL answer

  struct Answer: Decodable {
    struct Search: Decodable {
      var nodes: [Node]
    }

    struct Payload: Decodable {
      var search: Search
    }

    var data: Payload
  }

  struct Repository: Decodable {
    var nameWithOwner: String
  }

  struct ReviewNode: Decodable {
    var state: String
    var author: GitHubMentions.Author?
  }

  /// A search result, empty when it is not a pull request.
  struct Node: Decodable {
    var url: String?
    var title: String?
    var number: Int?
    var isDraft: Bool?
    var reviewDecision: String?
    var repository: Repository?
    var author: GitHubMentions.Author?
    var latestReviews: GitHubMentions.Connection<ReviewNode>?

    var pullRequest: OwnPullRequest? {
      guard let url, let title, let number, let repository else {
        return nil
      }
      let reviews = (latestReviews?.nodes ?? []).compactMap { $0 }.map {
        PullRequestReview(state: $0.state, author: $0.author?.login ?? "", isBot: $0.author?.typename == "Bot")
      }
      return OwnPullRequest(
        pullRequest: PullRequest(
          url: url, title: title, number: number, repository: repository.nameWithOwner, author: author?.login ?? ""),
        isDraft: isDraft ?? false, reviewDecision: reviewDecision, reviews: reviews)
    }
  }
}
