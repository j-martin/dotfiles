import Foundation

/// A pull request, as returned by `gh search prs --json url,title,number,repository,author`.
public struct PullRequest: Equatable, Sendable, Codable {
  /// The `repository` field of `gh search prs`.
  public struct Repository: Equatable, Sendable, Codable {
    public var nameWithOwner: String

    public init(nameWithOwner: String) {
      self.nameWithOwner = nameWithOwner
    }
  }

  /// The `author` field of `gh search prs`.
  public struct Author: Equatable, Sendable, Codable {
    public var login: String

    public init(login: String) {
      self.login = login
    }
  }

  public var url: String
  public var title: String
  public var number: Int
  public var repository: Repository
  public var author: Author

  public init(url: String, title: String, number: Int, repository: String, author: String) {
    self.url = url
    self.title = title
    self.number = number
    self.repository = Repository(nameWithOwner: repository)
    self.author = Author(login: author)
  }
}

/// Plans the Reminders changes of `nailgun sync github-reviews`.
public enum GitHubReviews {
  /// Starts the note of every reminder of the sync, followed by the pull request URL.
  public static let marker = "github-review-reminders"
  /// Reminders turns hashtags in the notes into tags.
  public static let tag = "#github"
  /// Fields `gh search prs --json` returns, decoded into `PullRequest`.
  public static let fields = "url,title,number,repository,author"
  /// Search query of the pull requests to review, the same filter as ric.
  public static let defaultQuery = "is:pr is:open draft:false archived:false review-requested:@me review:none"

  nonisolated(unsafe) private static let noteID =
    #/^github-review-reminders <(https://github\.com/[^/\t\n\f\r ]+/[^/\t\n\f\r ]+/pull/[0-9]+)>$/#

  /// Returns the query fetching the reminders of the sync in `list`, the default list when empty.
  public static func reminderQuery(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the `gh` arguments searching the pull requests matching `query`, excluding the repositories of
  /// `ignoredRepositories`, the value of `RIC_IGNORED_REPOSITORIES`.
  public static func searchArguments(query: String, ignoredRepositories: String) -> [String] {
    return ["search", "prs", "--limit", "200", "--json", fields, "--"]
      + query.split(whereSeparator: \.isWhitespace).map(String.init)
      + ignoredReposQualifiers(ignoredRepositories)
  }

  /// Converts a comma-separated list of OWNER/REPO into GitHub search exclusion qualifiers.
  public static func ignoredReposQualifiers(_ value: String) -> [String] {
    return value.split(separator: ",", omittingEmptySubsequences: false)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .map { "-repo:" + $0 }
  }

  /// Returns the pull request URL following the marker on the first line of the note, or "" when there is none.
  public static func noteURL(_ body: String) -> String {
    let line = body.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    guard let match = line.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: noteID) else {
      return ""
    }
    return String(match.1)
  }

  /// Returns the reminders to create or reopen for the `requested` pull requests, and to complete for the pull
  /// requests no longer requested, in the order of `reminders`.
  public static func plan(requested: [PullRequest], reminders: [ReminderItem]) -> ReminderChanges {
    var byURL: [String: [ReminderItem]] = [:]
    var urls: [String] = []
    for reminder in reminders {
      let url = noteURL(reminder.body)
      if url.isEmpty {
        continue
      }
      if byURL[url] == nil {
        urls.append(url)
      }
      byURL[url, default: []].append(reminder)
    }

    var create: [NewReminder] = []
    var reopen: [ReminderUpdate] = []
    let requestedURLs = Set(requested.map(\.url))
    for pullRequest in requested {
      let existing = byURL[pullRequest.url] ?? []
      if existing.isEmpty {
        create.append(newReminder(pullRequest))
      } else if !existing.contains(where: { !$0.completed }) {
        reopen.append(ReminderUpdate(id: existing[0].id))
      }
    }

    let complete = urls.filter { !requestedURLs.contains($0) }
      .flatMap { byURL[$0] ?? [] }
      .filter { !$0.completed }
      .map { ReminderUpdate(id: $0.id) }
    return ReminderChanges(create: create, complete: complete, reopen: reopen)
  }

  /// Returns the reminder of `pullRequest`.
  static func newReminder(_ pullRequest: PullRequest) -> NewReminder {
    return NewReminder(
      title: "👀 Review \(pullRequest.repository.nameWithOwner)#\(pullRequest.number): \(pullRequest.title)",
      notes: "\(marker) <\(pullRequest.url)>\n\nby \(pullRequest.author.login)\n\n\(tag)"
    )
  }
}
