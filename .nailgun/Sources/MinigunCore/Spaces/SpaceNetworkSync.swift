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

  public init(
    url: String, state: String, title: String = "", number: Int? = nil, head: String? = nil, headSHA: String? = nil,
    base: String? = nil, author: String? = nil, body: String? = nil, reviewers: [String] = []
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
  }
}

/// Where the network sync finds pull requests.
public protocol PullRequestSource {
  /// Returns the pull requests of `branch` in `repo` (`<owner>/<name>`), any state.
  func pullRequests(repo: String, branch: String) throws -> [PullRequestInfo]
  /// Returns the pull request at `url`.
  func pullRequest(url: String) throws -> PullRequestInfo
  /// Returns the URLs of the pull requests of `owner`'s repos mentioning `text`, e.g. a ticket, whatever their state.
  func pullRequests(mentioning text: String, owner: String) throws -> [String]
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
        base: base?.ref, author: user?.login, body: body, reviewers: requestedReviewers?.map(\.login) ?? [])
    }
  }

  public func pullRequests(repo: String, branch: String) throws -> [PullRequestInfo] {
    let owner = repo.split(separator: "/").first.map(String.init) ?? repo
    let head = (owner + ":" + branch).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? branch
    return try api.items(Pull.self, "repos/\(repo)/pulls?state=all&per_page=30&head=\(head)").map(\.info)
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
/// (the tickets of its folder, branches and PRs, each refreshed from its tracker).
public struct SpaceNetworkSync {
  public var settings: SpacesSettings
  public var trackers: Trackers
  public var pullRequests: PullRequestSource?
  public var report: (String) -> Void
  /// Adds the links of the space's tickets to its contexts; without it, they are not looked for.
  public var contexts: SpaceContextFinder?
  /// Keeps review spaces on their PR's head; without it, they are left as they are.
  public var reviews: SpaceReview?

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
  public static func gitHubRepo(at path: String) -> String? {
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
    reviews?.refresh(local)
    let prs = fetchPullRequests(of: local)
    let tasks = fetchTasks(of: local, titles: prs.map(\.title))
    let written = try SpaceLock.with(space: space.path) {
      var current = store.load(space.path)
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
      try text.write(toFile: current.configPath, atomically: true, encoding: .utf8)
      try SpaceAgentsFile.write(current)
      return current
    }
    guard let contexts else {
      return written
    }
    return try contexts.record(ticketLinks(of: written), in: written)
  }

  /// Returns the links of the space's tickets; a ticket its tracker cannot read is reported and skipped.
  func ticketLinks(of space: Space) -> [FoundLink] {
    var links: [FoundLink] = []
    for task in space.config.tasks {
      do {
        let urls = try trackers.tracker(task.tracker).links(of: task.key)
        links += urls.map { FoundLink(url: $0, note: "from \(task.key)") }
      } catch {
        report("Could not read the links of \(task.key): \(error)")
      }
    }
    return links
  }

  /// Returns the space's PRs with their fresh state, then the PRs of its worktrees' branches not listed yet.
  func fetchPullRequests(of space: Space) -> [PullRequestInfo] {
    guard let source = pullRequests else {
      return space.config.prs.map { PullRequestInfo(url: $0.url, state: $0.state ?? "open") }
    }
    var result: [PullRequestInfo] = []
    for pr in space.config.prs {
      do {
        result.append(try source.pullRequest(url: pr.url))
      } catch {
        report("Could not refresh \(pr.url): \(error)")
        result.append(PullRequestInfo(url: pr.url, state: pr.state ?? "open"))
      }
    }
    for repo in space.config.repos where repo.kind == .worktree {
      guard let branch = repo.branch, let name = Self.gitHubRepo(at: space.path + "/" + repo.path) else {
        continue
      }
      do {
        for pr in try source.pullRequests(repo: name, branch: branch)
        where !result.contains(where: { $0.url == pr.url }) {
          result.append(pr)
        }
      } catch {
        report("Could not list the PRs of \(name) \(branch): \(error)")
      }
    }
    return result
  }

  /// Returns the space's tasks, those of its folder, branches and PR `titles` added, each refreshed from its tracker;
  /// a task its tracker cannot fetch is kept as it was.
  func fetchTasks(of space: Space, titles: [String]) -> [SpaceTask] {
    var tasks = space.config.tasks
    var keys = space.tickets + space.config.repos.compactMap(\.ticket)
    keys += titles.compactMap { SpaceName.ticket(in: $0) }
    for key in keys where !tasks.contains(where: { $0.key == key }) {
      tasks.append(SpaceTask(key: key))
    }
    return tasks.map { task in
      do {
        let tracker = try trackers.tracker(task.tracker)
        let fetched = try tracker.task(task.key)
        return SpaceTask(
          tracker: tracker.name, key: task.key, title: fetched.title, status: fetched.status, url: fetched.url)
      } catch {
        report("Could not refresh \(task.key): \(error)")
        return task
      }
    }
  }

  /// Returns `current` with the states of `fetched`, and the fetched PRs it lacks appended.
  static func merge(prs current: [SpacePullRequest], with fetched: [PullRequestInfo]) -> [SpacePullRequest] {
    var result = current
    for pr in fetched {
      if let index = result.firstIndex(where: { $0.url == pr.url }) {
        result[index].state = pr.state
      } else {
        result.append(SpacePullRequest(url: pr.url, state: pr.state))
      }
    }
    return result
  }

  /// Returns `current` with the fields of `fetched`, the fetched tasks it lacks appended, and the task `first` (the
  /// folder's ticket) first.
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
