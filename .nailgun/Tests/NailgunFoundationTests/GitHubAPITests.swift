import Foundation
import Testing

@testable import NailgunFoundation

/// Answers GitHub API requests with `answer(method, path and query, body)`, `Link` headers included.
private func fakeAPI(
  _ answer: @escaping @Sendable (String, String, [String: Any]?) throws -> (String, String?)
) -> GitHubAPI {
  return GitHubAPI(token: "secret") { method, url, headers, body in
    #expect(headers["Authorization"] == "Bearer secret")
    let path = String(url.absoluteString.dropFirst(GitHubAPI.baseURL.absoluteString.count))
    let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let (data, link) = try answer(method, path, json)
    return (Data(data.utf8), link)
  }
}

@Suite struct GitHubAPITests {
  @Test func followsTheNextLinkOfEachPage() throws {
    let api = fakeAPI { _, path, _ in
      switch path {
      case "orgs/a/repos?per_page=100":
        return (
          #"[{"full_name":"a/x"}]"#, #"<https://api.github.com/orgs/a/repos?page=2>; rel="next", <x>; rel="last""#
        )
      case "orgs/a/repos?page=2": return (#"[{"full_name":"a/y"}]"#, #"<https://api.github.com/x>; rel="prev""#)
      default: throw GitHubAPI.Failure("unexpected \(path)")
      }
    }
    let repositories = try api.items([String: String].self, "orgs/a/repos?per_page=100")
    #expect(repositories.compactMap { $0["full_name"] } == ["a/x", "a/y"])
  }

  @Test func followsTheGraphQLPageInfoWithTheEndCursor() throws {
    let api = fakeAPI { method, path, body in
      #expect(method == "POST" && path == "graphql")
      let variables = body?["variables"] as? [String: Any]
      #expect(variables?["org"] as? String == "acme")
      if variables?["endCursor"] as? String == "c1" {
        return (#"{"data":{"o":{"m":{"pageInfo":{"hasNextPage":false,"endCursor":"c2"},"nodes":[2]}}}}"#, nil)
      }
      return (#"{"data":{"o":{"m":{"pageInfo":{"hasNextPage":true,"endCursor":"c1"},"nodes":[1]}}}}"#, nil)
    }
    let pages = try api.graphql("query", variables: ["org": "acme"])
    #expect(pages.map { GitHubAPI.value($0, at: ["data", "o", "m", "nodes"]) as? [Int] } == [[1], [2]])
  }

  @Test func failsOnGraphQLErrors() {
    let api = fakeAPI { _, _, _ in (#"{"errors":[{"message":"no such org"}]}"#, nil) }
    #expect(throws: GitHubAPI.Failure.self) { try api.graphql("query", variables: [:]) }
  }

  @Test func decodesTheKeyringTokenOfGh() {
    let encoded = GitHubAPI.keyringPrefix + Data("gho_abc".utf8).base64EncodedString()
    #expect(GitHubAPI.token(keyringValue: encoded + "\n") == "gho_abc")
    #expect(GitHubAPI.token(keyringValue: "ghp_plain") == "ghp_plain")
  }

  @Test func readsTheUserOfGhHosts() {
    let hosts = "github.com:\n    user: jane\n    git_protocol: https\n"
    #expect(GitHubAPI.user(hostsYAML: hosts) == "jane")
    #expect(GitHubAPI.user(hostsYAML: "{}") == nil)
    #expect(GitHubAPI.hostsToken(hostsYAML: hosts) == nil)
    #expect(GitHubAPI.hostsToken(hostsYAML: "github.com:\n    oauth_token: gho_x\n") == "gho_x")
  }
}

@Suite struct GitHubRepositoryListTests {
  let api = fakeAPI { _, path, _ in
    switch path {
    case "user/orgs?per_page=100": return (#"[{"login":"acme"},{"login":"beta"}]"#, nil)
    case "orgs/acme/repos?per_page=100":
      return (#"[{"full_name":"acme/a","archived":false},{"full_name":"acme/old","archived":true}]"#, nil)
    case "orgs/beta/repos?per_page=100": return (#"[{"full_name":"beta/b"}]"#, nil)
    case "user/repos?per_page=100&affiliation=owner,collaborator":
      return (#"[{"full_name":"jane/dotfiles"},{"full_name":"acme/a"}]"#, nil)
    default: throw GitHubAPI.Failure("unexpected \(path)")
    }
  }

  @Test func listsOrganizationAndOwnRepositoriesWithoutArchivedOnes() throws {
    #expect(try GitHubRepositoryList.fetch(api) == ["acme/a", "beta/b", "jane/dotfiles"])
  }

  @Test func cachesTheList() throws {
    let path = NSTemporaryDirectory() + "nailgun-core-repositories-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    try GitHubRepositoryList.refresh(api, cache: path, now: now)
    #expect(
      GitHubRepositoryList.load(path)
        == GitHubRepositoryList.Cache(updated: now, repositories: ["acme/a", "beta/b", "jane/dotfiles"]))
  }
}
