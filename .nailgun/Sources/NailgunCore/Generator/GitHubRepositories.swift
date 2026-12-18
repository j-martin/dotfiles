import Foundation

/// Repositories of the organizations of the authenticated user, a file per organization, archived ones left out.
/// The repositories of the organizations are fetched concurrently.
public enum GitHubRepositories {
  /// `groupPrefix` and `filePrefix` are followed by the organization, a file per organization.
  static let groupPrefix = "GitHub - Repository - "
  static let filePrefix = "github-repositories-"
  /// The prefix of the files written before `repositories` was spelled out, removed.
  static let legacyFilePrefix = "github-repos-"

  /// Returns the `<org>/<repository>` names of the repositories of `org` that are not archived.
  static func list(_ context: GeneratorContext, org: String) throws -> [String] {
    return try context.gitHub().repositories(org)
  }

  /// Returns a snippet per repository of `org`, `<repository>` as description and `<org>/<repository>` as text, the organization
  /// being in the group name.
  static func group(org: String, repositories: [String]) -> GeneratedGroup {
    let snippets = repositories.map { repository in
      let name = repository.hasPrefix(org + "/") ? String(repository.dropFirst(org.count + 1)) : repository
      return GeneratedSnippet(description: name, text: repository)
    }
    return GeneratedGroup(name: groupPrefix + org, snippets: snippets)
  }

  /// Writes the repositories of each organization of the authenticated user, removing the files of the organizations
  /// the user left. No file is written when an organization fails.
  public static func generate(_ context: GeneratorContext) throws {
    let orgs = try GitHubCoworkers.listOrgs(context)
    let repositories = try Concurrent.map(orgs) { org in
      do {
        return try list(context, org: org)
      } catch {
        throw GeneratorError("fetching the repositories of \(org): \(error)")
      }
    }
    var written: Set<String> = []
    for (org, orgRepositories) in zip(orgs, repositories) where !orgRepositories.isEmpty {
      let file = GeneratorFiles.safeFileName(prefix: filePrefix, name: org)
      try context.write(file, group(org: org, repositories: orgRepositories))
      written.insert(file)
    }
    try context.removeStaleFiles(prefix: filePrefix, keep: written)
    try context.removeStaleFiles(prefix: legacyFilePrefix, keep: [])
  }
}
