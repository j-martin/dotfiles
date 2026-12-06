import Foundation

/// A pull request found by GitHub's issue search.
public struct PullRequest: Equatable, Sendable, Codable {
  /// The repository of a pull request.
  public struct Repository: Equatable, Sendable, Codable {
    public var nameWithOwner: String

    public init(nameWithOwner: String) {
      self.nameWithOwner = nameWithOwner
    }
  }

  /// The author of a pull request.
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
  /// Pull requests searched at most.
  public static let searchLimit = 200
  /// Search query of the pull requests to review, the same filter as ric.
  public static let defaultQuery = "is:pr is:open draft:false archived:false review-requested:@me review:none"

  nonisolated(unsafe) private static let noteID =
    #/^github-review-reminders <(https://github\.com/[^/\t\n\f\r ]+/[^/\t\n\f\r ]+/pull/[0-9]+)>$/#

  /// Returns the query fetching the reminders of the sync in `list`, the default list when empty.
  public static func reminderQuery(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the search query of the pull requests matching `query`, excluding the repositories of
  /// `ignoredRepositories`, comma separated `owner/name`.
  public static func searchQuery(query: String, ignoredRepositories: String) -> String {
    return (query.split(whereSeparator: \.isWhitespace).map(String.init) + ignoredReposQualifiers(ignoredRepositories))
      .joined(separator: " ")
  }

  /// An item of GitHub's issue search, `search/issues`.
  struct SearchItem: Decodable {
    struct User: Decodable {
      var login: String
    }

    var htmlURL: String
    var title: String
    var number: Int
    /// The API URL of the repository, `https://api.github.com/repos/<owner>/<name>`.
    var repositoryURL: String
    var user: User?

    private enum CodingKeys: String, CodingKey {
      case htmlURL = "html_url"
      case repositoryURL = "repository_url"
      case title, number, user
    }

    var pullRequest: PullRequest {
      let repository = repositoryURL.components(separatedBy: "/repos/").last ?? repositoryURL
      return PullRequest(url: htmlURL, title: title, number: number, repository: repository, author: user?.login ?? "")
    }
  }

  struct SearchPage: Decodable {
    var items: [SearchItem]
  }

  /// Returns up to `searchLimit` pull requests matching `query`, excluding `ignoredRepositories`, like
  /// `gh search prs`.
  public static func search(_ api: GitHubAPI, query: String, ignoredRepositories: String) throws -> [PullRequest] {
    var components = URLComponents()
    components.path = "search/issues"
    components.queryItems = [
      URLQueryItem(name: "q", value: searchQuery(query: query, ignoredRepositories: ignoredRepositories)),
      URLQueryItem(name: "per_page", value: "100"),
    ]
    guard let path = components.string else {
      throw GitHubAPI.Failure("invalid search query: \(query)")
    }
    let pages = try api.pages(path, maxPages: searchLimit / 100)
    let items = try pages.flatMap { try JSONDecoder().decode(SearchPage.self, from: $0).items }
    return items.prefix(searchLimit).map(\.pullRequest)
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

  /// Starts the line of the notes, after the first, naming the review space of the pull request.
  public static let spaceLinePrefix = "space: "
  /// Starts each line the sync prints for a pull request newly requested, followed by its URL, a tab and its title.
  public static let newRequestPrefix = "new review request: "

  /// Returns `body` with its space line naming `space`, or without one when `space` is nil; the first line, the
  /// reminder's identity, is kept.
  public static func notes(_ body: String, space: String?) -> String {
    var lines = body.components(separatedBy: "\n")
    if lines.count > 1 && lines[1].hasPrefix(spaceLinePrefix) {
      lines.remove(at: 1)
    }
    if let space {
      lines.insert(spaceLinePrefix + space, at: min(1, lines.count))
    }
    return lines.joined(separator: "\n")
  }

  /// Returns the notes changes keeping the space line of the open reminders of the sync in step with `space`, the
  /// review space of a pull request URL.
  public static func spaceUpdates(_ reminders: [ReminderItem], space: (String) -> String?) -> [ReminderUpdate] {
    return reminders.compactMap { reminder in
      let url = noteURL(reminder.body)
      guard !reminder.completed, !url.isEmpty else {
        return nil
      }
      let updated = notes(reminder.body, space: space(url))
      return updated == reminder.body ? nil : ReminderUpdate(id: reminder.id, notes: updated)
    }
  }

  /// Returns the line printed for a pull request newly requested.
  public static func newRequestLine(_ pullRequest: PullRequest) -> String {
    let title = pullRequest.title.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
    return newRequestPrefix + pullRequest.url + "\t"
      + "\(pullRequest.repository.nameWithOwner)#\(pullRequest.number) \(title)"
  }

  /// Returns the URL and title of a line printed for a pull request newly requested, nil for another line.
  public static func newRequest(in line: String) -> (url: String, title: String)? {
    guard line.hasPrefix(newRequestPrefix) else {
      return nil
    }
    let parts = line.dropFirst(newRequestPrefix.count).split(separator: "\t", maxSplits: 1).map(String.init)
    guard let url = parts.first, !url.isEmpty else {
      return nil
    }
    return (url, parts.count > 1 ? parts[1] : url)
  }

  /// Returns the reminder of `pullRequest`.
  static func newReminder(_ pullRequest: PullRequest) -> NewReminder {
    return NewReminder(
      title: "👀 Review \(pullRequest.repository.nameWithOwner)#\(pullRequest.number): \(pullRequest.title)",
      notes: "\(marker) <\(pullRequest.url)>\n\nby \(pullRequest.author.login)\n\n\(tag)"
    )
  }
}
