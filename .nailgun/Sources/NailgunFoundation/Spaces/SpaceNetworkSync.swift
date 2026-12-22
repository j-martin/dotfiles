import Foundation

/// A pull request as the network sync sees it.
public struct PullRequestInfo: Equatable, Sendable {
  public var url: String
  /// `open`, `draft`, `merged` or `closed`.
  public var state: String
  public var title: String
  public var number: Int?
  /// The head branch, and its commit.
  public var head: String?
  public var headSHA: String?
  /// The base branch.
  public var base: String?
  public var author: String?
  public var body: String?
  /// The logins of the requested reviewers.
  public var reviewers: [String]
  /// When it last changed: a commit, comment, review or state change.
  public var updatedAt: Date?

  public init(
    url: String, state: String, title: String = "", number: Int? = nil, head: String? = nil, headSHA: String? = nil,
    base: String? = nil, author: String? = nil, body: String? = nil, reviewers: [String] = [], updatedAt: Date? = nil
  ) {
    self.url = url
    self.state = state
    self.title = title
    self.number = number
    self.head = head
    self.headSHA = headSHA
    self.base = base
    self.author = author
    self.body = body
    self.reviewers = reviewers
    self.updatedAt = updatedAt
  }
}

/// Where the network sync finds pull requests.
public protocol PullRequestSource {
  /// Returns the pull requests of `branch` in `repository` (`<owner>/<name>`), any state.
  func pullRequests(repository: String, branch: String) throws -> [PullRequestInfo]
  /// Returns the pull request at `url`.
  func pullRequest(url: String) throws -> PullRequestInfo
  /// Returns the URLs of the pull requests of `owner`'s repositories mentioning `text`, e.g. a ticket, whatever their state.
  func pullRequests(mentioning text: String, owner: String) throws -> [String]
  /// Returns the reviews of the pull request at `url`, its author unknown (`pullRequestAuthor` nil).
  func reviews(url: String) throws -> [PullRequestReview]
}

extension PullRequestSource {
  /// Returns no reviews, for a source that cannot read them.
  public func reviews(url: String) throws -> [PullRequestReview] {
    return []
  }
}

/// Pull requests through the GitHub REST API.
public struct GitHubPullRequests: PullRequestSource {
  public var api: GitHubAPI

  /// Returns the source over `api`.
  public init(api: GitHubAPI) {
    self.api = api
  }

  struct Pull: Decodable {
    var htmlURL: String
    var title: String?
    var state: String?
    var draft: Bool?
    var mergedAt: String?
    var updatedAt: String?
    var number: Int?
    var body: String?
    var head: Ref?
    var base: Ref?
    var user: User?
    var requestedReviewers: [User]?

    struct Ref: Decodable {
      var ref: String
      var sha: String?
    }

    struct User: Decodable {
      var login: String
    }

    enum CodingKeys: String, CodingKey {
      case htmlURL = "html_url"
      case title, state, draft, number, body, head, base, user
      case mergedAt = "merged_at"
      case updatedAt = "updated_at"
      case requestedReviewers = "requested_reviewers"
    }

    var info: PullRequestInfo {
      let state: String
      if mergedAt != nil {
        state = "merged"
      } else if self.state == "closed" {
        state = "closed"
      } else if draft == true {
        state = "draft"
      } else {
        state = "open"
      }
      return PullRequestInfo(
        url: htmlURL, state: state, title: title ?? "", number: number, head: head?.ref, headSHA: head?.sha,
        base: base?.ref, author: user?.login, body: body, reviewers: requestedReviewers?.map(\.login) ?? [],
        updatedAt: updatedAt.flatMap { ISO8601DateFormatter().date(from: $0) })
    }
  }

  public func pullRequests(repository: String, branch: String) throws -> [PullRequestInfo] {
    let owner = repository.split(separator: "/").first.map(String.init) ?? repository
    let head = (owner + ":" + branch).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? branch
    return try api.items(Pull.self, "repos/\(repository)/pulls?state=all&per_page=30&head=\(head)").map(\.info)
  }

  struct Review: Decodable {
    var user: Pull.User?
    var state: String
    var submittedAt: String?

    enum CodingKeys: String, CodingKey {
      case user, state
      case submittedAt = "submitted_at"
    }
  }

  public func reviews(url: String) throws -> [PullRequestReview] {
    guard let path = Self.apiPath(of: url) else {
      throw GitHubAPI.Failure("not a GitHub pull request URL: \(url)")
    }
    let shown = SpaceReview.reference(url).map { "\($0.name)#\($0.number)" } ?? url
    return try api.items(Review.self, path + "/reviews?per_page=100").compactMap { review in
      guard let login = review.user?.login, let date = review.submittedAt.flatMap(ISO8601DateFormatter().date) else {
        return nil
      }
      return PullRequestReview(
        pullRequest: shown, pullRequestAuthor: nil, author: login, state: review.state, submittedAt: date)
    }
  }

  public func pullRequest(url: String) throws -> PullRequestInfo {
    guard let path = Self.apiPath(of: url) else {
      throw GitHubAPI.Failure("not a GitHub pull request URL: \(url)")
    }
    guard let page = try api.pages(path, maxPages: 1).first else {
      throw GitHubAPI.Failure("no answer for \(path)")
    }
    return try JSONDecoder().decode(Pull.self, from: page).info
  }

  struct SearchPage: Decodable {
    var items: [Item]

    struct Item: Decodable {
      var htmlURL: String

      enum CodingKeys: String, CodingKey {
        case htmlURL = "html_url"
      }
    }
  }

  public func pullRequests(mentioning text: String, owner: String) throws -> [String] {
    var components = URLComponents()
    components.path = "search/issues"
    components.queryItems = [
      URLQueryItem(name: "q", value: "\"\(text)\" is:pr user:\(owner)"),
      URLQueryItem(name: "per_page", value: "30"),
    ]
    guard let path = components.string, let page = try api.pages(path, maxPages: 1).first else {
      throw GitHubAPI.Failure("no answer searching for \(text)")
    }
    return try JSONDecoder().decode(SearchPage.self, from: page).items.map(\.htmlURL)
  }

  /// Returns the REST path of a pull request URL, e.g. `repos/org/api/pulls/12`.
  static func apiPath(of url: String) -> String? {
    guard let match = url.firstMatch(of: /github\.com\/([^\/]+)\/([^\/]+)\/pull\/([0-9]+)/) else {
      return nil
    }
    return "repos/\(match.1)/\(match.2)/pulls/\(match.3)"
  }
}

/// The network part of `space sync`: the space's PRs (those of its branches, and every entry's state) and its tasks
/// (the tickets of its directory, branches and PRs, each refreshed from its tracker).
public struct SpaceNetworkSync {
  public var settings: SpacesSettings
  public var trackers: Trackers
  public var pullRequests: PullRequestSource?
  public var report: (String) -> Void
  /// Adds the links of the space's tickets to its contexts; without it, they are not looked for.
  public var contexts: SpaceContextFinder?
  /// Keeps review spaces on their PR's head; without it, they are left as they are.
  public var reviews: SpaceReview?
  /// Requests a space sends at once, e.g. its PRs refreshed together.
  public static let workers = 8

  /// Returns the sync; without `pullRequests`, PRs are left as they are.
  public init(
    settings: SpacesSettings, trackers: Trackers, pullRequests: PullRequestSource?,
    contexts: SpaceContextFinder? = nil, reviews: SpaceReview? = nil, report: @escaping (String) -> Void
  ) {
    self.settings = settings
    self.trackers = trackers
    self.pullRequests = pullRequests
    self.contexts = contexts
    self.reviews = reviews
    self.report = report
  }

  /// Returns `<owner>/<name>` of the GitHub `origin` of the repository at `path`, nil for another forge or none.
  public static func gitHubRepository(at path: String) -> String? {
    guard let url = try? SpaceGit.git(["remote", "get-url", "origin"], in: path), let target = GitClone.target(url),
      target.path.hasPrefix("github.com/")
    else {
      return nil
    }
    return target.name
  }

  /// Syncs the local part, then fetches and writes the PRs and tasks under the space's lock, never removing any.
  /// Returns the space as written.
  @discardableResult
  public func sync(_ space: Space, store: SpaceStore) throws -> Space {
    report("Syncing \(space.displayName)…")
    let local = try SpaceSync(settings: settings, report: report).syncLocal(space, store: store)
    for warning in SpaceSync.unsavedClones(of: local) {
      report("⚠️ " + warning)
    }
    let fetched = Concurrent.Locked([PullRequestInfo]())
    let sync = Concurrent.Shared(self)
    Concurrent.perform(2) { index in
      if index == 0 {
        sync.value.reviews?.refresh(local)
      } else {
        let prs = sync.value.fetchPullRequests(of: local)
        fetched.withLock { $0 = prs }
      }
    }
    let prs = fetched.withLock { $0 }
    let tasks = fetchTasks(of: local, titles: prs.map(\.title))
    let reviews = local.config.snoozed == nil ? [] : fetchReviews(of: prs)
    let written = try SpaceLock.with(space: space.path) {
      var current = store.load(space.path)
      let before = current.config.prs
      let mergedPRs = Self.merge(prs: current.config.prs, with: prs)
      let mergedTasks = Self.merge(tasks: current.config.tasks, with: tasks, first: local.tickets.first)
      var text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      if mergedPRs != current.config.prs {
        text = SpaceYAML.replace(key: "prs", with: SpaceYAML.value(of: mergedPRs), in: text)
        current.config.prs = mergedPRs
      }
      if mergedTasks != current.config.tasks {
        text = SpaceYAML.replace(key: "tasks", with: SpaceYAML.value(of: mergedTasks), in: text)
        current.config.tasks = mergedTasks
      }
      if let snooze = current.config.snoozed, let reason = snooze.wakeReason(tasks: mergedTasks, reviews: reviews) {
        let wake = SpaceWake(at: Date(), reason: reason)
        text = SpaceYAML.replace(key: "woke", with: wake.value, in: SpaceYAML.remove(key: "snoozed", in: text))
        current.config.snoozed = nil
        current.config.woke = wake
        report("\(current.displayName) woke: \(reason)")
      }
      if current.config.woke == nil,
        let wake = SpaceMerge.mergedReminder(
          before: before, after: mergedPRs, tasks: mergedTasks, directory: current.directory)
      {
        text = SpaceYAML.replace(key: "woke", with: wake.value, in: SpaceYAML.remove(key: "snoozed", in: text))
        current.config.snoozed = nil
        current.config.woke = wake
        report("\(current.displayName): \(wake.reason)")
      }
      try text.write(toFile: current.configPath, atomically: true, encoding: .utf8)
      try SpaceAgentsFile.write(current)
      return current
    }
    guard let contexts else {
      return written
    }
    return try contexts.record(ticketLinks(of: written), in: written)
  }

  /// Returns the reviews of the open PRs of `prs`, each with its PR's author; a PR whose reviews cannot be read is
  /// reported and skipped.
  func fetchReviews(of prs: [PullRequestInfo]) -> [PullRequestReview] {
    guard pullRequests != nil else {
      return []
    }
    let open = prs.filter { $0.state == "open" || $0.state == "draft" }
    return each(open) { sync, pr -> [PullRequestReview] in
      do {
        return try sync.pullRequests?.reviews(url: pr.url).map { review in
          var review = review
          review.pullRequestAuthor = pr.author
          return review
        } ?? []
      } catch {
        sync.report("Could not read the reviews of \(pr.url): \(error)")
        return []
      }
    }.flatMap { $0 }
  }

  /// Returns the URL of `task` in its tracker, its key when the tracker cannot be made.
  func link(_ task: SpaceTask) -> String {
    return task.url ?? (try? trackers.tracker(task.tracker).url(of: task.key)) ?? task.key
  }

  /// Returns the links of the space's tickets; a ticket its tracker cannot read is reported and skipped.
  func ticketLinks(of space: Space) -> [FoundLink] {
    return each(space.config.tasks) { sync, task in
      do {
        let urls = try sync.trackers.tracker(task.tracker).links(of: task.key)
        return urls.map { FoundLink(url: $0, note: "from \(task.key)") }
      } catch {
        sync.report("Could not read the links of \(sync.link(task)): \(error)")
        return []
      }
    }.flatMap { $0 }
  }

  /// Returns `body` applied to each item, in order, `workers` items at once.
  private func each<T: Sendable, R: Sendable>(_ items: [T], _ body: @escaping (SpaceNetworkSync, T) -> R) -> [R] {
    let shared = Concurrent.Shared((sync: self, body: body))
    return (try? Concurrent.map(items, workers: Self.workers) { shared.value.body(shared.value.sync, $0) }) ?? []
  }

  /// Returns the space's PRs with their fresh state, then the PRs of its worktrees' branches not listed yet.
  func fetchPullRequests(of space: Space) -> [PullRequestInfo] {
    guard pullRequests != nil else {
      return space.config.prs.map { PullRequestInfo(url: $0.url, state: $0.state ?? "open") }
    }
    var result = each(space.config.prs) { sync, pr -> PullRequestInfo in
      do {
        return try sync.pullRequests!.pullRequest(url: pr.url)
      } catch {
        sync.report("Could not refresh \(pr.url): \(error)")
        return PullRequestInfo(url: pr.url, state: pr.state ?? "open")
      }
    }
    let worktrees = space.config.repositories.filter { $0.branch != nil }
    let ofBranches = each(worktrees) { sync, repository -> [PullRequestInfo] in
      guard let branch = repository.branch, let name = Self.gitHubRepository(at: space.path + "/" + repository.path)
      else {
        return []
      }
      do {
        return try sync.pullRequests!.pullRequests(repository: name, branch: branch)
      } catch {
        sync.report("Could not list the PRs of \(name) \(branch): \(error)")
        return []
      }
    }
    for pr in ofBranches.flatMap({ $0 }) where !result.contains(where: { $0.url == pr.url }) {
      result.append(pr)
    }
    return result
  }

  /// Returns the space's tasks, those of its directory, branches and PR `titles` added, each refreshed from its tracker;
  /// a task its tracker cannot fetch is kept as it was.
  func fetchTasks(of space: Space, titles: [String]) -> [SpaceTask] {
    var tasks = space.config.tasks
    var keys = space.tickets + space.config.repositories.compactMap(\.ticket)
    keys += titles.compactMap { SpaceName.ticket(in: $0) }
    for key in keys where !tasks.contains(where: { $0.key == key }) {
      tasks.append(SpaceTask(key: key))
    }
    return each(tasks) { sync, task in
      do {
        let tracker = try sync.trackers.tracker(task.tracker)
        let fetched = try tracker.task(task.key)
        return SpaceTask(
          tracker: tracker.name, key: task.key, title: fetched.title, status: fetched.status, url: fetched.url,
          done: fetched.stage == .done ? true : nil)
      } catch {
        sync.report("Could not refresh \(sync.link(task)): \(error)")
        return task
      }
    }
  }

  /// Returns `current` with the states, titles and head branches of `fetched` (a title or branch not read is kept), and
  /// the fetched PRs it lacks appended.
  static func merge(prs current: [SpacePullRequest], with fetched: [PullRequestInfo]) -> [SpacePullRequest] {
    var result = current
    for pr in fetched {
      let title = pr.title.isEmpty ? nil : pr.title
      if let index = result.firstIndex(where: { $0.url == pr.url }) {
        result[index].state = pr.state
        result[index].title = title ?? result[index].title
        result[index].branch = pr.head ?? result[index].branch
      } else {
        result.append(SpacePullRequest(url: pr.url, state: pr.state, title: title, branch: pr.head))
      }
    }
    return result
  }

  /// Returns `current` with the fields of `fetched`, the fetched tasks it lacks appended, and the task `first` (the
  /// directory's ticket) first.
  static func merge(tasks current: [SpaceTask], with fetched: [SpaceTask], first: String?) -> [SpaceTask] {
    var result = current
    for task in fetched {
      if let index = result.firstIndex(where: { $0.key == task.key }) {
        result[index] = task
      } else {
        result.append(task)
      }
    }
    if let first, let index = result.firstIndex(where: { $0.key == first }), index > 0 {
      result.insert(result.remove(at: index), at: 0)
    }
    return result
  }
}
