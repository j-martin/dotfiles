import Foundation

/// Members of the organizations returned by `gh org list`, a login file and an email file per organization, named
/// from their SAML/SSO identity, whose NameID is the work email, e.g. jane.doe@example.com -> Jane Doe, since the SAML
/// attributes hold no name. The GitHub profile name, then the login, are the fallbacks. The organizations, and the
/// members and the SAML identities of each, are fetched concurrently.
public enum GitHubCoworkers {
  /// The group and file prefixes are followed by the organization, a file per organization. The file prefixes also
  /// match the combined files written before, removed as stale.
  static let loginsGroupPrefix = "GitHub - Coworkers - "
  static let loginsFilePrefix = "coworkers-github"
  static let emailsGroupPrefix = "Email - "
  static let emailsFilePrefix = "coworkers-email"

  /// A member of an organization.
  struct Member: Decodable, Equatable {
    var login: String
    var name: String

    /// Returns a member with `login` and its profile `name`.
    init(login: String, name: String) {
      self.login = login
      self.name = name
    }

    /// Decodes a member, a missing or null name being empty.
    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      login = try container.decodeIfPresent(String.self, forKey: .login) ?? ""
      name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
      case login, name
    }
  }

  /// The SAML identity of a member, its email being its NameID.
  struct SAMLIdentity: Decodable, Equatable {
    var login: String
    var email: String
  }

  /// A member with the name shown in the picker.
  struct Coworker: Equatable {
    var login: String
    var email: String
    var name: String
  }

  static let membersQuery = """

    query($org: String!, $endCursor: String) {
      organization(login: $org) {
        membersWithRole(first: 100, after: $endCursor) {
          pageInfo { hasNextPage endCursor }
          nodes { login name }
        }
      }
    }
    """

  static let samlQuery = """

    query($org: String!, $endCursor: String) {
      organization(login: $org) {
        samlIdentityProvider {
          externalIdentities(first: 100, after: $endCursor) {
            pageInfo { hasNextPage endCursor }
            nodes { user { login } samlIdentity { nameId } }
          }
        }
      }
    }
    """

  /// Returns the organizations of the authenticated user, increasing gh's limit until the complete list fits.
  static func listOrgs(_ context: GeneratorContext) throws -> [String] {
    var limit = 100
    while true {
      let output: String
      do {
        output = try context.text("gh", "org", "list", "--limit", String(limit))
      } catch {
        throw GeneratorError("listing GitHub organizations: \(error)")
      }
      let orgs = output.split(whereSeparator: \.isWhitespace).map(String.init)
      if orgs.count < limit {
        return orgs
      }
      limit *= 2
    }
  }

  /// Runs a paginated GraphQL query on `org` and decodes each JSON line printed by `jq` into a `T`.
  static func graphql<T: Decodable>(_ context: GeneratorContext, query: String, org: String, jq: String) throws -> [T] {
    let output = try context.text(
      "gh", "api", "graphql", "--paginate", "-f", "query=" + query, "-f", "org=" + org, "--jq", jq)
    let decoder = JSONDecoder()
    return try output.split(whereSeparator: \.isNewline).compactMap { line in
      if line.allSatisfy(\.isWhitespace) {
        return nil
      }
      do {
        return try decoder.decode(T.self, from: Data(line.utf8))
      } catch {
        throw GeneratorError("decoding gh output: \(error)")
      }
    }
  }

  /// Returns the members of `org` and their SAML identities, fetched concurrently.
  static func fetch(_ context: GeneratorContext, org: String) throws -> ([Member], [SAMLIdentity]) {
    let members = Concurrent.Locked<Result<[Member], Error>?>(nil)
    let identities = Concurrent.Locked<Result<[SAMLIdentity], Error>?>(nil)
    Concurrent.perform(2) { index in
      if index == 0 {
        let result = Result<[Member], Error> {
          try graphql(context, query: membersQuery, org: org, jq: ".data.organization.membersWithRole.nodes[]")
        }
        members.withLock { $0 = result }
      } else {
        let result = Result<[SAMLIdentity], Error> {
          try graphql(
            context, query: samlQuery, org: org,
            jq: ".data.organization.samlIdentityProvider.externalIdentities.nodes[]?"
              + " | select(.user != null) | {login: .user.login, email: (.samlIdentity.nameId // \"\")}")
        }
        identities.withLock { $0 = result }
      }
    }
    return (try members.withLock { $0! }.get(), try identities.withLock { $0! }.get())
  }

  /// Returns the name of a first.last email, e.g. jean-martin.archer@example.com -> Jean-Martin Archer, or "" for
  /// other emails.
  static func nameFromEmail(_ email: String) -> String {
    let lowered = email.lowercased()
    guard let at = lowered.firstIndex(of: "@") else {
      return ""
    }
    let local = lowered[..<at]
    guard local.wholeMatch(of: /[a-z]+(-[a-z]+)*(\.[a-z]+(-[a-z]+)*)+/) != nil else {
      return ""
    }
    return local.split(separator: ".").map { word in
      word.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
    }.joined(separator: " ")
  }

  /// Returns the members named from their SAML email, otherwise their profile name, otherwise their login.
  static func coworkers(_ members: [Member], _ identities: [SAMLIdentity]) -> [Coworker] {
    var emails: [String: String] = [:]
    for identity in identities {
      emails[identity.login] = identity.email
    }
    return members.map { member in
      let email = emails[member.login] ?? ""
      var name = nameFromEmail(email)
      if name.isEmpty {
        name = member.name.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if name.isEmpty {
        name = member.login
      }
      return Coworker(login: member.login, email: email, name: name)
    }
  }

  /// Returns a group named `name` with unique, non-empty snippet texts.
  static func group(_ name: String, _ all: [Coworker], text: (Coworker) -> String) -> GeneratedGroup {
    var snippets: [GeneratedSnippet] = []
    var seen: Set<String> = []
    for coworker in all {
      let value = text(coworker)
      if !value.isEmpty && seen.insert(value).inserted {
        snippets.append(GeneratedSnippet(description: coworker.name, text: value))
      }
    }
    return GeneratedGroup(name: name, snippets: snippets)
  }

  /// Returns the coworkers of `org`, failing when it has no members.
  static func fetchCoworkers(_ context: GeneratorContext, org: String) throws -> [Coworker] {
    let (members, identities) = try fetch(context, org: org)
    if members.isEmpty {
      throw GeneratorError("no members found in \(org)")
    }
    return coworkers(members, identities)
  }

  /// Writes the coworker groups of each organization of the authenticated user, removing the files of the
  /// organizations the user left. No file is written when an organization fails.
  public static func generate(_ context: GeneratorContext) throws {
    let orgs = try listOrgs(context)
    if orgs.isEmpty {
      context.output("No GitHub organizations found; skipping")
      return
    }
    let all = try Concurrent.map(orgs) { org in
      do {
        return try fetchCoworkers(context, org: org)
      } catch {
        throw GeneratorError("fetching \(org): \(error)")
      }
    }
    var written: Set<String> = []
    for (org, coworkers) in zip(orgs, all) {
      let groups = [
        (loginsFilePrefix, group(loginsGroupPrefix + org, coworkers) { $0.login }),
        (emailsFilePrefix, group(emailsGroupPrefix + org, coworkers) { $0.email }),
      ]
      for (prefix, group) in groups where !group.snippets.isEmpty {
        let file = GeneratorFiles.safeFileName(prefix: prefix + "-", name: org)
        try context.write(file, group)
        written.insert(file)
      }
    }
    try context.removeStaleFiles(prefix: loginsFilePrefix, keep: written)
    try context.removeStaleFiles(prefix: emailsFilePrefix, keep: written)
  }
}
