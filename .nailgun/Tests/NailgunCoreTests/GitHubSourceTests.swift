import Foundation
import Testing

@testable import NailgunCore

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

@Suite struct GitHubSourceTests {
  @Test func readsTheOrganizationsRepositoriesAndTeams() throws {
    let source = GitHubSource.live(
      fakeAPI { _, path, _ in
        switch path {
        case "user/orgs?per_page=100": return (#"[{"login":"acme"}]"#, nil)
        case "orgs/acme/repos?per_page=100":
          return (#"[{"full_name":"acme/a","archived":false},{"full_name":"acme/old","archived":true}]"#, nil)
        case "orgs/acme/teams?per_page=100": return (#"[{"slug":"sre","name":"SRE"},{"slug":"ops","name":""}]"#, nil)
        default: throw GitHubAPI.Failure("unexpected \(path)")
        }
      })
    #expect(try source.orgs() == ["acme"])
    #expect(try source.repositories("acme") == ["acme/a"])
    #expect(try source.teams("acme") == [.init(slug: "sre", name: "SRE"), .init(slug: "ops", name: "ops")])
  }

  @Test func readsTheMembersAndTheirSAMLIdentities() throws {
    let source = GitHubSource.live(
      fakeAPI { _, _, body in
        let query = body?["query"] as? String ?? ""
        if query.contains("membersWithRole") {
          return (
            #"{"data":{"organization":{"membersWithRole":{"pageInfo":{"hasNextPage":false},"#
              + #""nodes":[{"login":"jane","name":"Jane"},{"login":"bot","name":null}]}}}}"#, nil
          )
        }
        return (
          #"{"data":{"organization":{"samlIdentityProvider":{"externalIdentities":{"pageInfo":{"hasNextPage":false},"#
            + #""nodes":[{"user":{"login":"jane"},"samlIdentity":{"nameId":"jane.doe@acme.test"}},"#
            + #"{"user":null,"samlIdentity":{"nameId":"gone@acme.test"}}]}}}}}"#, nil
        )
      })
    #expect(try source.members("acme") == [.init(login: "jane", name: "Jane"), .init(login: "bot", name: "")])
    #expect(try source.identities("acme") == [.init(login: "jane", email: "jane.doe@acme.test")])
  }

  @Test func readsNoIdentitiesWithoutASAMLProvider() throws {
    let source = GitHubSource.live(
      fakeAPI { _, _, _ in (#"{"data":{"organization":{"samlIdentityProvider":null}}}"#, nil) })
    #expect(try source.identities("acme").isEmpty)
  }
}
