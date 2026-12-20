import Foundation
import Testing

@testable import NailgunCore

/// Returns a project with `id`, `name` and its parent.
private func project(_ id: String, _ name: String, _ parentType: String, _ parentID: String) -> GCPProjects.Project {
  return GCPProjects.Project(id, name, parentType: parentType, parentID: parentID)
}

@Suite struct GeneratorGCPTests {
  @Test func directoryOrgsResolvesEachDirectoryOnce() throws {
    let projects = [
      project("a", "", "folder", "2"), project("b", "", "folder", "2"), project("c", "", "folder", "3"),
      project("d", "", "organization", "1"),
    ]
    let calls = Concurrent.Locked<[String: Int]>([:])
    let orgOf = ["a": "1", "b": "1", "c": "9"]
    let got = try GCPProjects.directoryOrgs(projects, workers: 2) { projectID in
      calls.withLock { $0[projectID, default: 0] += 1 }
      return orgOf[projectID] ?? ""
    }
    #expect(got == ["2": "1", "3": "9"])
    #expect(calls.withLock { $0 } == ["a": 1, "c": 1])
  }

  @Test func directoryOrgsReturnsLookupErrors() {
    #expect(throws: GeneratorError.self) {
      try GCPProjects.directoryOrgs([project("a", "", "folder", "2")], workers: 2) { _ in
        throw GeneratorError("denied")
      }
    }
  }

  @Test func projectGroupsSplitsProjectsByOrg() {
    let projects = [
      project("zed-prod", "Zed", "folder", "2"), project("api-dev", "", "organization", "1"),
      project("other", "Other", "organization", "9"), project("other-directory", "Other directory", "folder", "3"),
      project("orphan", "Orphan", "", ""), project("sys-123", "Apps Script", "organization", "1"),
      project("web", "Web", "organization", "5"),
    ]
    let got = GCPProjects.projectGroups(
      projects, directoriesOrg: ["2": "1", "3": "9"], orgs: ["1": "example.com", "5": "other.org"])
    #expect(
      got == [
        "1": GeneratedGroup(
          name: "GCP - Project - example.com",
          unsorted: [.init(description: "api-dev", text: "api-dev"), .init(description: "Zed", text: "zed-prod")]),
        "5": GeneratedGroup(name: "GCP - Project - other.org", unsorted: [.init(description: "Web", text: "web")]),
      ])
  }

  @Test func orgGroupMapsNamesToIDs() {
    let got = GCPProjects.orgGroup([
      .init(name: "organizations/2", displayName: "example.com"), .init(name: "organizations/1", displayName: ""),
    ])
    #expect(
      got
        == GeneratedGroup(
          name: "GCP - Organization",
          unsorted: [.init(description: "1", text: "1"), .init(description: "example.com", text: "2")]))
  }

  @Test func billingGroupKeepsOpenAccounts() {
    let got = GCPProjects.billingGroup([
      .init(name: "billingAccounts/AAA-BBB", displayName: "Main", open: true),
      .init(name: "billingAccounts/CCC-DDD", displayName: "Closed", open: false),
      .init(name: "billingAccounts/EEE-FFF", displayName: "", open: true),
    ])
    #expect(
      got
        == GeneratedGroup(
          name: "GCP - Billing Account",
          unsorted: [.init(description: "EEE-FFF", text: "EEE-FFF"), .init(description: "Main", text: "AAA-BBB")]))
  }

  @Test func projectsDecodeMissingFieldsAsEmpty() throws {
    let json = #"[{"projectId":"a","parent":{"type":"folder","id":"2"}},{"projectId":"b","name":"B"}]"#
    let got = try JSONDecoder().decode([GCPProjects.Project].self, from: Data(json.utf8))
    #expect(got == [project("a", "", "folder", "2"), project("b", "B", "", "")])
  }

  @Test func zoneGroupsKeepsCanadaAndUS() {
    let url = "https://www.googleapis.com/compute/v1/projects/p/regions/"
    let zones: [GCPZones.Zone] = [
      .init(name: "us-east4-b", region: url + "us-east4"), .init(name: "us-east4-a", region: url + "us-east4"),
      .init(name: "northamerica-northeast1-a", region: url + "northamerica-northeast1"),
      .init(name: "northamerica-south1-a", region: url + "northamerica-south1"),
      .init(name: "europe-west1-b", region: url + "europe-west1"), .init(name: "us-new9-a", region: url + "us-new9"),
    ]
    let (regions, zoneGroup) = GCPZones.groups(zones)
    #expect(
      regions
        == GeneratedGroup(
          name: "GCP - Region",
          unsorted: [
            .init(description: "Ashburn, Virginia (us-east4)", text: "us-east4"),
            .init(description: "Montréal, Québec (northamerica-northeast1)", text: "northamerica-northeast1"),
            .init(description: "us-new9", text: "us-new9"),
          ]))
    #expect(
      zoneGroup
        == GeneratedGroup(
          name: "GCP - Zone",
          unsorted: [
            .init(description: "Ashburn, Virginia (us-east4-a)", text: "us-east4-a"),
            .init(description: "Ashburn, Virginia (us-east4-b)", text: "us-east4-b"),
            .init(description: "Montréal, Québec (northamerica-northeast1-a)", text: "northamerica-northeast1-a"),
            .init(description: "us-new9-a", text: "us-new9-a"),
          ]))
  }

  @Test(arguments: [("a/b/c", "c"), ("a/b/", "b"), ("c", "c"), ("", "."), ("//", "/")])
  func baseIsLikeGo(path: String, base: String) {
    #expect(GCPZones.base(path) == base)
  }

  @Test func dnsProjectsMatchesIDOrNameIgnoringCase() {
    let projects = [
      project("acme-dns-123", "Acme", "organization", "1"), project("acme-net", "Shared DNS", "organization", "1"),
      project("acme-web", "Web", "organization", "1"),
    ]
    #expect(GCPDNS.projects(projects) == ["acme-dns-123", "acme-net"])
  }

  @Test func dnsRecordGroupListsTypesPerFQDN() {
    let got = GCPDNS.group([
      .init(name: "example.com.", type: "TXT"), .init(name: "www.example.com.", type: "CNAME"),
      .init(name: "example.com.", type: "A"), .init(name: "example.com.", type: "A"),
    ])
    #expect(
      got
        == GeneratedGroup(
          name: "GCP - DNS Record",
          unsorted: [
            .init(description: "example.com (A, TXT)", text: "example.com"),
            .init(description: "www.example.com (CNAME)", text: "www.example.com"),
          ]))
  }
}
