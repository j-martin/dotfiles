import Foundation
import Yams

/// GitHub's REST and GraphQL APIs, with `gh`'s token, replacing `gh api`: REST pages followed through their `Link`
/// header, GraphQL pages through the first `pageInfo` of each answer, like `gh api --paginate`.
public struct GitHubAPI: Sendable {
  /// Sends `method` to `url` with `body`, and returns the answer and its `Link` header, throwing on a status that is
  /// not 2xx.
  public typealias Send =
    @Sendable (
      _ method: String, _ url: URL, _ headers: [String: String], _ body: Data?
    ) throws -> (data: Data, link: String?)

  /// A failed request or answer of the API.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String

    public init(_ description: String) {
      self.description = description
    }
  }

  /// Prefix of the tokens `gh` stores in the keychain through go-keyring, followed by their base64.
  public static let keyringPrefix = "go-keyring-base64:"
  public static let baseURL = URL(string: "https://api.github.com/")!

  private let token: String
  private let send: Send

  /// Returns the API authenticated with `token`, sending requests with `send`.
  public init(token: String, send: @escaping Send) {
    self.token = token
    self.send = send
  }

  private var headers: [String: String] {
    return [
      "Authorization": "Bearer " + token, "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28",
    ]
  }

  /// Returns the pages of the REST `path`, e.g. `orgs/acme/repos?per_page=100`, at most `maxPages`.
  public func pages(_ path: String, maxPages: Int = 100) throws -> [Data] {
    guard var url = URL(string: path, relativeTo: Self.baseURL) else {
      throw Failure("invalid GitHub API path: \(path)")
    }
    var pages: [Data] = []
    while pages.count < maxPages {
      let answer = try send("GET", url, headers, nil)
      pages.append(answer.data)
      guard let next = answer.link.flatMap(Self.nextLink) else {
        break
      }
      url = next
    }
    return pages
  }

  /// Returns the items of every page of the REST `path`, each page being a JSON array of `T`.
  public func items<T: Decodable>(_ type: T.Type, _ path: String) throws -> [T] {
    return try pages(path).flatMap { page in
      do {
        return try JSONDecoder().decode([T].self, from: page)
      } catch {
        throw Failure("decoding \(path): \(error)")
      }
    }
  }

  /// Returns every answer of the GraphQL `query` with `variables`, following the first `pageInfo` of each answer with
  /// the `$endCursor` variable.
  public func graphql(_ query: String, variables: [String: String]) throws -> [Data] {
    var variables: [String: Any] = variables
    var pages: [Data] = []
    while true {
      let body = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
      let data = try send("POST", Self.baseURL.appendingPathComponent("graphql"), headers, body).data
      let object = try? JSONSerialization.jsonObject(with: data)
      if let errors = (object as? [String: Any])?["errors"] as? [[String: Any]], !errors.isEmpty {
        let messages = errors.compactMap { $0["message"] as? String }.joined(separator: ", ")
        throw Failure("GitHub GraphQL failed: \(messages)")
      }
      pages.append(data)
      guard let page = object.flatMap(Self.pageInfo), page.hasNextPage, let cursor = page.endCursor else {
        return pages
      }
      variables["endCursor"] = cursor
    }
  }

  /// Returns the `rel="next"` URL of a `Link` header, nil on the last page.
  public static func nextLink(_ header: String) -> URL? {
    for part in header.split(separator: ",") where part.contains(#"rel="next""#) {
      guard let start = part.firstIndex(of: "<"), let end = part.firstIndex(of: ">"), start < end else {
        continue
      }
      return URL(string: String(part[part.index(after: start)..<end]))
    }
    return nil
  }

  /// Returns the first `pageInfo` of a GraphQL answer, searched depth first.
  static func pageInfo(_ object: Any) -> (hasNextPage: Bool, endCursor: String?)? {
    if let dictionary = object as? [String: Any] {
      if let info = dictionary["pageInfo"] as? [String: Any] {
        return (info["hasNextPage"] as? Bool ?? false, info["endCursor"] as? String)
      }
      for key in dictionary.keys.sorted() {
        if let found = dictionary[key].flatMap(pageInfo) {
          return found
        }
      }
    } else if let array = object as? [Any] {
      for element in array {
        if let found = pageInfo(element) {
          return found
        }
      }
    }
    return nil
  }

  /// Returns the value at `path` of a JSON answer, e.g. `["data", "organization", "nodes"]`, nil when missing.
  public static func value(_ data: Data, at path: [String]) -> Any? {
    var current = try? JSONSerialization.jsonObject(with: data)
    for key in path {
      current = (current as? [String: Any])?[key]
    }
    return current
  }

  /// Returns the token of a keychain item of `gh`, decoding go-keyring's base64.
  public static func token(keyringValue: String) -> String {
    let value = keyringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.hasPrefix(keyringPrefix), let data = Data(base64Encoded: String(value.dropFirst(keyringPrefix.count)))
    else {
      return value
    }
    return String(decoding: data, as: UTF8.self)
  }

  /// Returns the token `gh` stored in its `hosts.yml` for `host` when it had no keychain, nil otherwise.
  public static func hostsToken(hostsYAML: String, host: String = "github.com") -> String? {
    let hosts = (try? Yams.load(yaml: hostsYAML)) as? [String: Any]
    let token = (hosts?[host] as? [String: Any])?["oauth_token"] as? String
    return token.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Returns the user `gh` is logged in as on `host`, from its `hosts.yml`.
  public static func user(hostsYAML: String, host: String = "github.com") -> String? {
    let hosts = (try? Yams.load(yaml: hostsYAML)) as? [String: Any]
    return (hosts?[host] as? [String: Any])?["user"] as? String
  }
}
