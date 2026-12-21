import Foundation

/// A comment on a pull request: a conversation comment, a review's body or a review comment on its code.
public struct PullRequestComment: Equatable, Sendable {
  public var url: String
  /// Login of the author, empty for a deleted user.
  public var author: String
  /// Whether the author is a bot, e.g. a code review summary mentioning everyone.
  public var isBot: Bool
  public var body: String
  public var createdAt: Date

  public init(url: String, author: String, isBot: Bool = false, body: String, createdAt: Date) {
    self.url = url
    self.author = author
    self.isBot = isBot
    self.body = body
    self.createdAt = createdAt
  }
}

/// A pull request mentioning the user, with its comments.
public struct MentioningPullRequest: Equatable, Sendable {
  public var pullRequest: PullRequest
  /// Whether it is open, its mentions being done once it is closed or merged.
  public var isOpen: Bool
  public var comments: [PullRequestComment]

  public init(pullRequest: PullRequest, isOpen: Bool, comments: [PullRequestComment]) {
    self.pullRequest = pullRequest
    self.isOpen = isOpen
    self.comments = comments
  }
}

/// A comment mentioning the user on a pull request.
public struct Mention: Equatable, Sendable {
  public var pullRequest: PullRequest
  public var comment: PullRequestComment
  /// Whether the user replied after it, or the pull request is closed: nothing left to do.
  public var isDone: Bool
}

/// Plans the Reminders changes of the comments mentioning the user on pull requests, synced by
/// `nailgun sync github-reviews`: one reminder per comment, created once, completed when the user commented on the pull
/// request after it, or it was closed.
public enum GitHubMentions {
  /// Starts the note of every mention reminder, followed by the comment URL.
  public static let marker = "github-mention-reminders"
  /// Days of pull request updates searched.
  public static let defaultDays = 7
  /// Pull requests searched at most, and comments and reviews read at most for each.
  static let searchLimit = 30
  static let commentLimit = 50
  static let reviewLimit = 30
  static let reviewCommentLimit = 20

  nonisolated(unsafe) private static let noteID = #/^github-mention-reminders <(https://github\.com/[^\t\n\f\r ]+)>$/#

  /// The GraphQL query of the pull requests matching `$q` with their comments, reviews and review comments, and the
  /// login of the user.
  public static let query = """
    query($q: String!) {
      viewer { login }
      search(query: $q, type: ISSUE, first: \(searchLimit)) {
        nodes {
          ... on PullRequest {
            url title number state
            repository { nameWithOwner }
            author { login }
            comments(last: \(commentLimit)) { nodes { ...comment } }
            reviews(last: \(reviewLimit)) {
              nodes { ...comment comments(first: \(reviewCommentLimit)) { nodes { ...comment } } }
            }
          }
        }
      }
    }
    fragment comment on Comment {
      body createdAt author { login __typename }
      ... on IssueComment { url }
      ... on PullRequestReview { url }
      ... on PullRequestReviewComment { url }
    }
    """

  /// Returns the reminders query of the mention reminders in `list`, the default list when empty.
  public static func reminderQuery(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the search query of the pull requests mentioning the user updated since `since`, excluding the
  /// repositories of `ignoredRepositories`, comma separated `owner/name`.
  public static func searchQuery(since: Date, ignoredRepositories: String) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withFullDate]
    return
      (["is:pr", "mentions:@me", "updated:>=" + formatter.string(from: since)]
      + GitHubReviews.ignoredRepositoriesQualifiers(ignoredRepositories)).joined(separator: " ")
  }

  /// Returns the login of the user and the pull requests of an answer to `query`.
  public static func decode(_ data: Data) throws -> (login: String, pullRequests: [MentioningPullRequest]) {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let answer = try decoder.decode(Answer.self, from: data)
    return (answer.data.viewer.login, answer.data.search.nodes.compactMap(\.pullRequest))
  }

  /// Returns whether `body` mentions `login`, as `@login`, ignoring the case and the quoted lines of a reply.
  public static func mentions(_ body: String, login: String) -> Bool {
    let login = login.lowercased()
    for line in body.lowercased().split(separator: "\n") {
      if line.trimmingCharacters(in: .whitespaces).hasPrefix(">") {
        continue
      }
      var rest = line[...]
      while let range = rest.range(of: "@" + login) {
        let before = range.lowerBound == line.startIndex ? nil : line[line.index(before: range.lowerBound)]
        let after = range.upperBound == line.endIndex ? nil : line[range.upperBound]
        if !isLoginCharacter(before) && !isLoginCharacter(after) && before != "/" {
          return true
        }
        rest = line[range.upperBound...]
      }
    }
    return false
  }

  private static func isLoginCharacter(_ character: Character?) -> Bool {
    guard let character else {
      return false
    }
    return character.isLetter || character.isNumber || character == "-" || character == "_"
  }

  /// Returns the comments of `pullRequests` mentioning `login` since `since`, from others than the user and bots,
  /// oldest first.
  public static func mentions(in pullRequests: [MentioningPullRequest], login: String, since: Date) -> [Mention] {
    var result: [Mention] = []
    for item in pullRequests {
      let own = item.comments.filter { $0.author.caseInsensitiveCompare(login) == .orderedSame }
      for comment in item.comments.sorted(by: { $0.createdAt < $1.createdAt }) {
        guard comment.createdAt >= since, !comment.isBot,
          comment.author.caseInsensitiveCompare(login) != .orderedSame, mentions(comment.body, login: login)
        else {
          continue
        }
        let replied = own.contains { $0.createdAt > comment.createdAt }
        result.append(Mention(pullRequest: item.pullRequest, comment: comment, isDone: replied || !item.isOpen))
      }
    }
    return result
  }

  /// Returns the comment URL following the marker on the first line of the note, or "" when there is none.
  public static func noteURL(_ body: String) -> String {
    let line = body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    guard let match = line.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: noteID) else {
      return ""
    }
    return String(match.1)
  }

  /// Returns the reminders to create for the `mentions` to do that have none yet, completed ones included so a
  /// reminder is never created twice, and to complete for the mentions done.
  public static func plan(mentions: [Mention], reminders: [ReminderItem]) -> ReminderChanges {
    var byURL: [String: [ReminderItem]] = [:]
    for reminder in reminders {
      let url = noteURL(reminder.body)
      if !url.isEmpty {
        byURL[url, default: []].append(reminder)
      }
    }
    var create: [NewReminder] = []
    var complete: [ReminderUpdate] = []
    var seen: Set<String> = []
    for mention in mentions where seen.insert(mention.comment.url).inserted {
      let existing = byURL[mention.comment.url] ?? []
      if mention.isDone {
        complete += existing.filter { !$0.completed }.map { ReminderUpdate(id: $0.id) }
      } else if existing.isEmpty {
        create.append(newReminder(mention))
      }
    }
    return ReminderChanges(create: create, complete: complete)
  }

  /// Returns the reminder of `mention`.
  static func newReminder(_ mention: Mention) -> NewReminder {
    let pullRequest = mention.pullRequest
    let body = SnippetMatcher.singleLine(mention.comment.body)
    let excerpt = body.count > 300 ? String(body.prefix(300)) + "…" : body
    let author = mention.comment.author.isEmpty ? "someone" : "@" + mention.comment.author
    return NewReminder(
      title: "💬 \(author) mentioned you on \(pullRequest.repository.nameWithOwner)#\(pullRequest.number): "
        + pullRequest.title + " " + GitHubReviews.tag,
      notes: "\(marker) <\(mention.comment.url)>\n\n\(excerpt)\n\n\(pullRequest.url)"
    )
  }

  // MARK: GraphQL answer

  struct Answer: Decodable {
    struct Viewer: Decodable {
      var login: String
    }

    struct Search: Decodable {
      var nodes: [Node]
    }

    struct Payload: Decodable {
      var viewer: Viewer
      var search: Search
    }

    var data: Payload
  }

  struct Author: Decodable {
    var login: String
    var typename: String?

    private enum CodingKeys: String, CodingKey {
      case login
      case typename = "__typename"
    }
  }

  struct Connection<T: Decodable>: Decodable {
    var nodes: [T?]
  }

  struct CommentNode: Decodable {
    var url: String
    var body: String
    var createdAt: Date
    var author: Author?
    var comments: Connection<CommentNode>?

    var comment: PullRequestComment {
      return PullRequestComment(
        url: url, author: author?.login ?? "", isBot: author?.typename == "Bot", body: body, createdAt: createdAt)
    }
  }

  struct Repository: Decodable {
    var nameWithOwner: String
  }

  /// A search result, empty when it is not a pull request.
  struct Node: Decodable {
    var url: String?
    var title: String?
    var number: Int?
    var state: String?
    var repository: Repository?
    var author: Author?
    var comments: Connection<CommentNode>?
    var reviews: Connection<CommentNode>?

    var pullRequest: MentioningPullRequest? {
      guard let url, let title, let number, let repository else {
        return nil
      }
      var comments = (comments?.nodes ?? []).compactMap { $0?.comment }
      for review in (reviews?.nodes ?? []).compactMap({ $0 }) {
        comments.append(review.comment)
        comments += (review.comments?.nodes ?? []).compactMap { $0?.comment }
      }
      return MentioningPullRequest(
        pullRequest: PullRequest(
          url: url, title: title, number: number, repository: repository.nameWithOwner, author: author?.login ?? ""),
        isOpen: state == "OPEN", comments: comments)
    }
  }
}
