import Foundation

/// GCP organizations and open billing accounts visible to the gcloud account, and the projects of the organizations,
/// including the ones in nested directories.
///
/// A single `gcloud projects list` fetches every visible project, concurrently with the organizations. The
/// organization of a directory comes from the ancestors of one of its projects, fetched concurrently, since listing or
/// describing directories is often denied.
public enum GCPProjects {
  /// `groupPrefix` and `filePrefix` are followed by the organization, a file per organization.
  static let groupPrefix = "GCP - Project - "
  static let filePrefix = "gcp-projects-"
  static let orgsGroupName = "GCP - Organization"
  static let orgsFile = "gcp-organizations.yaml"
  static let billingGroupName = "GCP - Billing Account"
  static let billingFile = "gcp-billing-accounts.yaml"
  /// Limits the concurrent gcloud processes, each one being slow to start.
  static let workers = 8
  /// Marks the projects Google creates, e.g. for Apps Script.
  static let ignoredPrefix = "sys-"

  /// A project, its parent being an organization or a directory.
  struct Project: Decodable, Equatable, Sendable {
    var projectID: String
    var name: String
    var parentType: String
    var parentID: String

    /// Returns a project with `projectID`, `name` and its parent.
    init(_ projectID: String, _ name: String, parentType: String, parentID: String) {
      self.projectID = projectID
      self.name = name
      self.parentType = parentType
      self.parentID = parentID
    }

    /// Decodes a project of `gcloud projects list`, missing fields being empty.
    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      projectID = try container.decodeIfPresent(String.self, forKey: .projectId) ?? ""
      name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
      let parent = try container.decodeIfPresent(Ancestor.self, forKey: .parent)
      parentType = parent?.type ?? ""
      parentID = parent?.id ?? ""
    }

    private enum CodingKeys: String, CodingKey {
      case projectId, name, parent
    }
  }

  /// An organization, its name being the resource name, e.g. `organizations/123`.
  struct Org: Decodable, Equatable, Sendable {
    var name: String
    var displayName: String?

    /// The organization ID, e.g. `organizations/123` -> `123`.
    var id: String {
      return name.hasPrefix("organizations/") ? String(name.dropFirst("organizations/".count)) : name
    }

    /// The display name of the organization, its ID when it has none.
    var label: String {
      return displayName.flatMap { $0.isEmpty ? nil : $0 } ?? id
    }
  }

  /// A billing account, its name being the resource name, e.g. `billingAccounts/012345-6789AB-CDEF01`.
  struct BillingAccount: Decodable, Equatable, Sendable {
    var name: String
    var displayName: String?
    var open: Bool?
  }

  /// An ancestor or the parent of a project, e.g. a directory or an organization.
  struct Ancestor: Decodable {
    var id: String?
    var type: String?
  }

  /// Returns the organizations visible to the gcloud account.
  static func listOrgs(_ context: GeneratorContext) throws -> [Org] {
    return try context.json(
      [Org].self, what: "the organizations", "gcloud", "organizations", "list", "--format=json")
  }

  /// Returns the billing accounts visible to the gcloud account.
  static func listBillingAccounts(_ context: GeneratorContext) throws -> [BillingAccount] {
    return try context.json(
      [BillingAccount].self, what: "the billing accounts", "gcloud", "billing", "accounts", "list", "--format=json")
  }

  /// Returns the active projects visible to the gcloud account.
  static func listProjects(_ context: GeneratorContext) throws -> [Project] {
    return try context.json(
      [Project].self, what: "the projects", "gcloud", "projects", "list", "--filter=lifecycleState:ACTIVE",
      "--format=json")
  }

  /// Returns the organization ID of a project from its ancestors, "" when it has none.
  static func projectOrg(_ context: GeneratorContext, projectID: String) throws -> String {
    let ancestors = try context.json(
      [Ancestor].self, what: "the ancestors of \(projectID)", "gcloud", "projects", "get-ancestors", projectID,
      "--format=json")
    return ancestors.first { $0.type == "organization" }.map { $0.id ?? "" } ?? ""
  }

  /// Returns a snippet per organization, its display name as description and its ID as text.
  static func orgGroup(_ orgs: [Org]) -> GeneratedGroup {
    return GeneratedGroup(
      name: orgsGroupName, snippets: orgs.map { GeneratedSnippet(description: $0.label, text: $0.id) })
  }

  /// Returns a snippet per open billing account, its display name as description and its ID as text.
  static func billingGroup(_ accounts: [BillingAccount]) -> GeneratedGroup {
    let snippets = accounts.filter { $0.open == true }.map { account in
      let id =
        account.name.hasPrefix("billingAccounts/")
        ? String(account.name.dropFirst("billingAccounts/".count)) : account.name
      let description = account.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? id
      return GeneratedSnippet(description: description, text: id)
    }
    return GeneratedGroup(name: billingGroupName, snippets: snippets)
  }

  /// Returns the organization ID of every directory holding projects, resolved from one of its projects with at most
  /// `workers` calls at once.
  static func directoryOrgs(
    _ projects: [Project], workers: Int, orgOf: @escaping @Sendable (String) throws -> String
  ) throws -> [String: String] {
    var directories: [String] = []
    var representatives: [String: String] = [:]
    for project in projects where project.parentType == "folder" && representatives[project.parentID] == nil {
      representatives[project.parentID] = project.projectID
      directories.append(project.parentID)
    }
    let orgs = try Concurrent.map(directories.map { representatives[$0]! }, workers: workers, orgOf)
    return Dictionary(uniqueKeysWithValues: zip(directories, orgs))
  }

  /// Returns a group per organization of `orgs`, keyed by ID with the display name as value, with a snippet per
  /// project, its name as description and its ID as text. The projects whose ID starts with `ignoredPrefix` are left
  /// out, as are the organizations without projects.
  static func projectGroups(
    _ projects: [Project], directoriesOrg: [String: String], orgs: [String: String]
  ) -> [String: GeneratedGroup] {
    var byOrg: [String: [GeneratedSnippet]] = [:]
    for project in projects where !project.projectID.hasPrefix(ignoredPrefix) {
      let org: String
      switch project.parentType {
      case "folder": org = directoriesOrg[project.parentID] ?? ""
      case "organization": org = project.parentID
      default: continue
      }
      guard orgs[org] != nil else {
        continue
      }
      let name = project.name.isEmpty ? project.projectID : project.name
      byOrg[org, default: []].append(GeneratedSnippet(description: name, text: project.projectID))
    }
    return byOrg.reduce(into: [:]) { groups, entry in
      groups[entry.key] = GeneratedGroup(name: groupPrefix + orgs[entry.key]!, snippets: entry.value)
    }
  }

  /// Returns the file of the projects of an organization, e.g. `example.com` -> `gcp-projects-example.com.yaml`.
  static func projectsFile(_ orgName: String) -> String {
    return GeneratorFiles.safeFileName(prefix: filePrefix, name: orgName)
  }

  /// Writes the organizations and billing accounts visible to the gcloud account, and the projects of the
  /// organizations.
  public static func generate(_ context: GeneratorContext) throws {
    let orgsResult = Concurrent.Locked<Result<[Org], Error>?>(nil)
    let projectsResult = Concurrent.Locked<Result<[Project], Error>?>(nil)
    let accountsResult = Concurrent.Locked<Result<[BillingAccount], Error>?>(nil)
    Concurrent.perform(3) { index in
      switch index {
      case 0:
        let result = Result { try listOrgs(context) }
        orgsResult.withLock { $0 = result }
      case 1:
        let result = Result { try listProjects(context) }
        projectsResult.withLock { $0 = result }
      default:
        let result = Result { try listBillingAccounts(context) }
        accountsResult.withLock { $0 = result }
      }
    }
    let orgs = try orgsResult.withLock { $0! }.get()
    let projects = try projectsResult.withLock { $0! }.get()
    let accounts = try accountsResult.withLock { $0! }.get()
    try context.write(billingFile, billingGroup(accounts))
    if orgs.isEmpty {
      throw GeneratorError("no organizations visible to the gcloud account")
    }
    try context.write(orgsFile, orgGroup(orgs))
    let directoriesOrg = try directoryOrgs(projects, workers: workers) { try projectOrg(context, projectID: $0) }
    var names: [String: String] = [:]
    for org in orgs {
      names[org.id] = org.label
    }
    var written: Set<String> = []
    for (org, group) in projectGroups(projects, directoriesOrg: directoriesOrg, orgs: names) {
      let file = projectsFile(names[org]!)
      try context.write(file, group)
      written.insert(file)
    }
    try context.removeStaleFiles(prefix: filePrefix, keep: written)
  }
}
