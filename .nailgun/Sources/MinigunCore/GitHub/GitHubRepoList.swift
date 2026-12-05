import Foundation

/// Every GitHub repository the user can open, for the repo picker: those of their organizations and their own and
/// collaborator ones, archived ones left out, cached in `~/.local/share/nailgun/github-repos.json`.
public enum GitHubRepoList {
  /// The cache file.
  public static let defaultCache = "~/.local/share/nailgun/github-repos.json"

  /// The cached list.
  public struct Cache: Codable, Equatable, Sendable {
    public var updated: Date
    /// `<org>/<repo>` names, sorted.
    public var repos: [String]

    /// Returns a cache.
    public init(updated: Date, repos: [String]) {
      self.updated = updated
      self.repos = repos
    }
  }

  struct Org: Decodable {
    var login: String
  }

  struct Repo: Decodable {
    var fullName: String
    var archived: Bool?

    enum CodingKeys: String, CodingKey {
      case fullName = "full_name"
      case archived
    }
  }

  /// Returns the logins of the user's organizations.
  public static func orgs(_ api: GitHubAPI) throws -> [String] {
    return try api.items(Org.self, "user/orgs?per_page=100").map(\.login)
  }

  /// Returns the `<org>/<repo>` names of the repositories of `org` that are not archived.
  public static func repos(_ api: GitHubAPI, org: String) throws -> [String] {
    return try api.items(Repo.self, "orgs/\(org)/repos?per_page=100").filter { $0.archived != true }.map(\.fullName)
  }

  /// Returns the user's own and collaborator repositories that are not archived.
  public static func userRepos(_ api: GitHubAPI) throws -> [String] {
    return try api.items(Repo.self, "user/repos?per_page=100&affiliation=owner,collaborator")
      .filter { $0.archived != true }.map(\.fullName)
  }

  /// Returns every repository: the organizations' fetched concurrently, and the user's, deduplicated and sorted.
  public static func fetch(_ api: GitHubAPI) throws -> [String] {
    let orgRepos = try Concurrent.map(try orgs(api)) { org in try repos(api, org: org) }
    return Array(Set(orgRepos.flatMap { $0 } + (try userRepos(api)))).sorted()
  }

  /// Returns the cache at `path`, nil when missing or unreadable.
  public static func load(_ path: String = defaultCache) -> Cache? {
    guard let data = FileManager.default.contents(atPath: Paths.expand(path)) else {
      return nil
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try? decoder.decode(Cache.self, from: data)
  }

  /// Writes `cache` to `path`.
  public static func save(_ cache: Cache, to path: String = defaultCache) throws {
    let file = Paths.expand(path)
    try FileManager.default.createDirectory(
      atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(cache).write(to: URL(fileURLWithPath: file), options: .atomic)
  }

  /// Fetches the list and writes it to the cache, returning it.
  @discardableResult
  public static func refresh(_ api: GitHubAPI, cache path: String = defaultCache, now: Date = Date()) throws -> Cache {
    let cache = Cache(updated: now, repos: try fetch(api))
    try save(cache, to: path)
    return cache
  }
}
