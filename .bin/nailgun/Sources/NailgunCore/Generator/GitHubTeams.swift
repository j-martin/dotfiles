import Foundation

/// Teams of the organizations returned by `gh org list`, a file per organization, inserted as `@<org>/<team>`
/// mentions. The teams of the organizations are fetched concurrently.
public enum GitHubTeams {
  /// `groupPrefix` and `filePrefix` are followed by the organization, a file per organization.
  static let groupPrefix = "GitHub - Team - "
  static let filePrefix = "github-teams-"

  /// A team of an organization, its slug used in mentions and its name shown in the picker.
  struct Team: Equatable, Sendable {
    var slug: String
    var name: String
  }

  /// Returns the teams of `org` visible to the authenticated user.
  static func list(_ context: GeneratorContext, org: String) throws -> [Team] {
    let output = try context.text(
      "gh", "api", "--paginate", "orgs/\(org)/teams?per_page=100", "--jq", #".[] | "\(.slug)\t\(.name)""#)
    return parse(output)
  }

  /// Returns the teams of the `<slug>\t<name>` lines of `output`, the slug being the name when it has none.
  static func parse(_ output: String) -> [Team] {
    var teams: [Team] = []
    for line in output.components(separatedBy: "\n") {
      let trimmed = line.replacing(/\r+$/, with: "")
      let fields = trimmed.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
      let slug = String(fields[0])
      if slug.isEmpty {
        continue
      }
      let name = fields.count > 1 && !fields[1].isEmpty ? String(fields[1]) : slug
      teams.append(Team(slug: slug, name: name))
    }
    return teams
  }

  /// Returns a snippet per team of `org`, its name as description and `@<org>/<slug>` as text.
  static func group(org: String, teams: [Team]) -> GeneratedGroup {
    let snippets = teams.map { GeneratedSnippet(description: $0.name, text: "@\(org)/\($0.slug)") }
    return GeneratedGroup(name: groupPrefix + org, snippets: snippets)
  }

  /// Writes the teams of each organization of the authenticated user, removing the files of the organizations the
  /// user left. No file is written when an organization fails.
  public static func generate(_ context: GeneratorContext) throws {
    let orgs = try GitHubCoworkers.listOrgs(context)
    let teams = try Concurrent.map(orgs) { org in
      do {
        return try list(context, org: org)
      } catch {
        throw GeneratorError("fetching the teams of \(org): \(error)")
      }
    }
    var written: Set<String> = []
    for (org, orgTeams) in zip(orgs, teams) where !orgTeams.isEmpty {
      let file = GeneratorFiles.safeFileName(prefix: filePrefix, name: org)
      try context.write(file, group(org: org, teams: orgTeams))
      written.insert(file)
    }
    try context.removeStaleFiles(prefix: filePrefix, keep: written)
  }
}
