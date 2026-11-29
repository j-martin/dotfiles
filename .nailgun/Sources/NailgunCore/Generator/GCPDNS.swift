import Foundation

/// Cloud DNS records of the GCP projects with dns in their ID or name, inserted as FQDNs without the trailing dot.
/// The zones of the projects, then the records of the zones, are fetched concurrently.
public enum GCPDNS {
  static let groupName = "GCP - DNS Record"
  static let file = "gcp-dns-records.yaml"
  /// Searched, ignoring case, in the project IDs and names.
  static let projectMarker = "dns"

  /// A Cloud DNS managed zone of a project.
  struct Zone: Equatable, Sendable {
    var project: String
    var name: String
  }

  /// A record set of a zone, its name having a trailing dot.
  struct Record: Decodable, Equatable, Sendable {
    var name: String
    var type: String
  }

  /// A managed zone as listed by gcloud.
  private struct ListedZone: Decodable {
    var name: String
  }

  /// Returns the IDs of the projects whose ID or name contains `projectMarker`, ignoring case.
  static func projects(_ projects: [GCPProjects.Project]) -> [String] {
    return projects.filter {
      $0.projectID.lowercased().contains(projectMarker) || $0.name.lowercased().contains(projectMarker)
    }.map(\.projectID)
  }

  /// Returns the managed zones of `project`.
  static func listZones(_ context: GeneratorContext, project: String) throws -> [Zone] {
    let zones = try context.json(
      [ListedZone].self, what: "the DNS zones of \(project)", "gcloud", "dns", "managed-zones", "list",
      "--project=\(project)", "--format=json(name)")
    return zones.map { Zone(project: project, name: $0.name) }
  }

  /// Returns the record sets of `zone`.
  static func listRecords(_ context: GeneratorContext, zone: Zone) throws -> [Record] {
    return try context.json(
      [Record].self, what: "the records of \(zone.project)/\(zone.name)", "gcloud", "dns", "record-sets", "list",
      "--project=\(zone.project)", "--zone=\(zone.name)", "--format=json(name,type)")
  }

  /// Returns a snippet per distinct FQDN of `records`, without the trailing dot, as text, and the FQDN followed by its
  /// sorted record types as description, e.g. `example.com (A, TXT)`.
  static func group(_ records: [Record]) -> GeneratedGroup {
    var types: [String: [String]] = [:]
    for record in records {
      let fqdn = record.name.hasSuffix(".") ? String(record.name.dropLast()) : record.name
      if fqdn.isEmpty {
        continue
      }
      if !(types[fqdn] ?? []).contains(record.type) {
        types[fqdn, default: []].append(record.type)
      }
    }
    let snippets = types.map { fqdn, fqdnTypes in
      GeneratedSnippet(description: "\(fqdn) (\(fqdnTypes.sorted().joined(separator: ", ")))", text: fqdn)
    }
    return GeneratedGroup(name: groupName, snippets: snippets)
  }

  /// Writes the Cloud DNS records of the projects with dns in their ID or name.
  public static func generate(_ context: GeneratorContext) throws {
    let ids = projects(try GCPProjects.listProjects(context))
    if ids.isEmpty {
      throw GeneratorError("no project with \"\(projectMarker)\" in its ID or name visible to the gcloud account")
    }
    let zones = try Concurrent.map(ids, workers: GCPProjects.workers) { try listZones(context, project: $0) }
    let records = try Concurrent.map(zones.flatMap { $0 }, workers: GCPProjects.workers) {
      try listRecords(context, zone: $0)
    }
    try context.write(file, group(records.flatMap { $0 }))
  }
}
