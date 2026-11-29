import Foundation

/// GCP regions and zones of North America, Canada and the US, from a single `gcloud compute zones list`, the regions
/// being derived from the zones. The location of a region, missing from gcloud, comes from `regionLocations`.
public enum GCPZones {
  static let regionsGroupName = "GCP - Region"
  static let regionsFile = "gcp-regions.yaml"
  static let zonesGroupName = "GCP - Zone"
  static let zonesFile = "gcp-zones.yaml"

  /// The prefixes of the region names of Canada and the US, excluding e.g. `northamerica-south1` in Mexico.
  static let regionPrefixes = ["us-", "northamerica-northeast"]

  /// The locations of the regions, see https://cloud.google.com/compute/docs/regions-zones.
  static let regionLocations = [
    "northamerica-northeast1": "Montréal, Québec",
    "northamerica-northeast2": "Toronto, Ontario",
    "us-central1": "Council Bluffs, Iowa",
    "us-east1": "Moncks Corner, South Carolina",
    "us-east4": "Ashburn, Virginia",
    "us-east5": "Columbus, Ohio",
    "us-south1": "Dallas, Texas",
    "us-west1": "The Dalles, Oregon",
    "us-west2": "Los Angeles, California",
    "us-west3": "Salt Lake City, Utah",
    "us-west4": "Las Vegas, Nevada",
  ]

  /// A zone, its region being the region URL, e.g. `https://www.googleapis.com/compute/v1/projects/p/regions/us-east4`.
  struct Zone: Decodable, Equatable {
    var name: String
    var region: String
  }

  /// Returns the zones visible to the gcloud account.
  static func list(_ context: GeneratorContext) throws -> [Zone] {
    return try context.json(
      [Zone].self, what: "the zones", "gcloud", "compute", "zones", "list", "--format=json(name,region)")
  }

  /// Returns whether `region` is in Canada or the US.
  static func isNorthAmerican(_ region: String) -> Bool {
    return regionPrefixes.contains { region.hasPrefix($0) }
  }

  /// Returns the description of a region or zone name, e.g. `Ashburn, Virginia (us-east4-a)`, the name alone when the
  /// location of the region is unknown.
  static func locationDescription(region: String, name: String) -> String {
    guard let location = regionLocations[region] else {
      return name
    }
    return "\(location) (\(name))"
  }

  /// Returns the last element of `path`, like Go's `path.Base`, e.g. `a/b/` -> `b`.
  static func base(_ path: String) -> String {
    if path.isEmpty {
      return "."
    }
    let trimmed = path.replacing(/\/+$/, with: "")
    if trimmed.isEmpty {
      return "/"
    }
    return trimmed.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? trimmed
  }

  /// Returns the groups of the North American regions and zones, their name as text.
  static func groups(_ zones: [Zone]) -> (regions: GeneratedGroup, zones: GeneratedGroup) {
    var regionSnippets: [GeneratedSnippet] = []
    var zoneSnippets: [GeneratedSnippet] = []
    var seen: Set<String> = []
    for zone in zones {
      let region = base(zone.region)
      if !isNorthAmerican(region) {
        continue
      }
      zoneSnippets.append(
        GeneratedSnippet(description: locationDescription(region: region, name: zone.name), text: zone.name))
      if seen.insert(region).inserted {
        regionSnippets.append(
          GeneratedSnippet(description: locationDescription(region: region, name: region), text: region))
      }
    }
    return (
      GeneratedGroup(name: regionsGroupName, snippets: regionSnippets),
      GeneratedGroup(name: zonesGroupName, snippets: zoneSnippets)
    )
  }

  /// Writes the North American regions and zones.
  public static func generate(_ context: GeneratorContext) throws {
    let (regions, zones) = groups(try list(context))
    if regions.snippets.isEmpty {
      throw GeneratorError("no North American zones visible to the gcloud account")
    }
    try context.write(regionsFile, regions)
    try context.write(zonesFile, zones)
  }
}
