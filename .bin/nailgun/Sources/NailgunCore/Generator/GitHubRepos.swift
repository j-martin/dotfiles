import Foundation

/// Repositories of the organizations returned by `gh org list`, a file per organization, archived ones left out.
/// The repositories of the organizations are fetched concurrently.
public enum GitHubRepos {
  /// `groupPrefix` and `filePrefix` are followed by the organization, a file per organization.
  static let groupPrefix = "GitHub - Repo - "
  static let filePrefix = "github-repos-"

  /// Returns the `<org>/<repo>` names of the repositories of `org` that are not archived.
  static func list(_ context: GeneratorContext, org: String) throws -> [String] {
    let output = try context.text(
      "gh", "api", "--paginate", "orgs/\(org)/repos?per_page=100", "--jq", ".[] | select(.archived | not) | .full_name")
    return output.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// Returns a snippet per repository of `org`, `<repo>` as description and `<org>/<repo>` as text, the organization
  /// being in the group name.
  static func group(org: String, repos: [String]) -> GeneratedGroup {
    let snippets = repos.map { repo in
      let name = repo.hasPrefix(org + "/") ? String(repo.dropFirst(org.count + 1)) : repo
      return GeneratedSnippet(description: name, text: repo)
    }
    return GeneratedGroup(name: groupPrefix + org, snippets: snippets)
  }

  /// Writes the repositories of each organization of the authenticated user, removing the files of the organizations
  /// the user left. No file is written when an organization fails.
  public static func generate(_ context: GeneratorContext) throws {
    let orgs = try GitHubCoworkers.listOrgs(context)
    let repos = try Concurrent.map(orgs) { org in
      do {
        return try list(context, org: org)
      } catch {
        throw GeneratorError("fetching the repositories of \(org): \(error)")
      }
    }
    var written: Set<String> = []
    for (org, orgRepos) in zip(orgs, repos) where !orgRepos.isEmpty {
      let file = GeneratorFiles.safeFileName(prefix: filePrefix, name: org)
      try context.write(file, group(org: org, repos: orgRepos))
      written.insert(file)
    }
    try context.removeStaleFiles(prefix: filePrefix, keep: written)
  }
}
