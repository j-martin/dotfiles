import Foundation

/// What the GitHub snippet sources read: the organizations of the authenticated user, and the repositories, teams,
/// members and SAML identities of each.
public struct GitHubSource: Sendable {
  var orgs: @Sendable () throws -> [String]
  /// The `<org>/<repo>` names of the repositories of an organization that are not archived.
  var repos: @Sendable (_ org: String) throws -> [String]
  var teams: @Sendable (_ org: String) throws -> [GitHubTeams.Team]
  var members: @Sendable (_ org: String) throws -> [GitHubCoworkers.Member]
  /// The SAML identities linked to a user.
  var identities: @Sendable (_ org: String) throws -> [GitHubCoworkers.SAMLIdentity]

  init(
    orgs: @escaping @Sendable () throws -> [String],
    repos: @escaping @Sendable (String) throws -> [String] = { _ in [] },
    teams: @escaping @Sendable (String) throws -> [GitHubTeams.Team] = { _ in [] },
    members: @escaping @Sendable (String) throws -> [GitHubCoworkers.Member] = { _ in [] },
    identities: @escaping @Sendable (String) throws -> [GitHubCoworkers.SAMLIdentity] = { _ in [] }
  ) {
    self.orgs = orgs
    self.repos = repos
    self.teams = teams
    self.members = members
    self.identities = identities
  }

  private struct Org: Decodable {
    var login: String
  }

  private struct Repo: Decodable {
    var fullName: String
    var archived: Bool?

    private enum CodingKeys: String, CodingKey {
      case fullName = "full_name"
      case archived
    }
  }

  private struct Team: Decodable {
    var slug: String
    var name: String?
  }

  /// Returns the source reading GitHub's API.
  public static func live(_ api: GitHubAPI) -> GitHubSource {
    return GitHubSource(
      orgs: { try api.items(Org.self, "user/orgs?per_page=100").map(\.login) },
      repos: { org in
        try api.items(Repo.self, "orgs/\(org)/repos?per_page=100").filter { $0.archived != true }.map(\.fullName)
      },
      teams: { org in
        try api.items(Team.self, "orgs/\(org)/teams?per_page=100").map { team in
          GitHubTeams.Team(slug: team.slug, name: team.name.flatMap { $0.isEmpty ? nil : $0 } ?? team.slug)
        }
      },
      members: { org in
        try nodes(api, GitHubCoworkers.membersQuery, org: org, path: ["membersWithRole"]).map { node in
          GitHubCoworkers.Member(login: node["login"] as? String ?? "", name: node["name"] as? String ?? "")
        }
      },
      identities: { org in
        try nodes(api, GitHubCoworkers.samlQuery, org: org, path: ["samlIdentityProvider", "externalIdentities"])
          .compactMap { node in
            guard let login = (node["user"] as? [String: Any])?["login"] as? String else {
              return nil
            }
            let email = (node["samlIdentity"] as? [String: Any])?["nameId"] as? String ?? ""
            return GitHubCoworkers.SAMLIdentity(login: login, email: email)
          }
      })
  }

  /// Returns the `nodes` at `path` of the organization in every page of the GraphQL `query`.
  private static func nodes(_ api: GitHubAPI, _ query: String, org: String, path: [String]) throws -> [[String: Any]] {
    return try api.graphql(query, variables: ["org": org]).flatMap { page in
      GitHubAPI.value(page, at: ["data", "organization"] + path + ["nodes"]) as? [[String: Any]] ?? []
    }
  }
}
