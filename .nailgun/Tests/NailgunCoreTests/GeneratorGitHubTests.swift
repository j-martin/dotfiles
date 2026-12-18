import Foundation
import Testing

@testable import NailgunCore

/// GitHub whose organizations are first and second, failing for `failOrg`.
private func githubFixture(failOrg: String = "") -> GitHubSource {
  return GitHubSource(
    orgs: { ["first", "second"] },
    members: { org in
      if org == failOrg {
        throw GeneratorError("permission denied")
      }
      return org == "first"
        ? [.init(login: "alice", name: "Alice Profile"), .init(login: "shared", name: "Sam Profile")]
        : [.init(login: "bob", name: "Bob Profile"), .init(login: "shared", name: "Sam Profile")]
    },
    identities: { org in
      return org == "first"
        ? [
          .init(login: "alice", email: "alice.smith@first.test"),
          .init(login: "shared", email: "sam.shared@first.test"),
        ]
        : [
          .init(login: "bob", email: "bob.jones@second.test"), .init(login: "shared", email: "sam.shared@second.test"),
        ]
    })
}

/// GitHub whose organizations are First, with `repositories` and `teams`, and empty.
private func perOrgFixture(repositories: [String] = [], teams: [GitHubTeams.Team] = []) -> GitHubSource {
  return GitHubSource(
    orgs: { ["First", "empty"] }, repositories: { $0 == "First" ? repositories : [] },
    teams: { $0 == "First" ? teams : [] })
}

/// GitHub whose only organization is first, failing every other call.
private let failingOrgFixture = GitHubSource(
  orgs: { ["first"] }, repositories: { _ in throw GeneratorError("permission denied") },
  teams: { _ in throw GeneratorError("permission denied") })

@Suite struct GeneratorGitHubTests {
  @Test func listOrgsReadsTheOrganizationsOfTheUser() throws {
    #expect(try GitHubCoworkers.listOrgs(GeneratorFixture.context(github: githubFixture())) == ["first", "second"])
  }

  @Test func listOrgsNeedsAToken() {
    #expect(throws: GeneratorError.self) { try GitHubCoworkers.listOrgs(GeneratorFixture.context { _ in "" }) }
  }

  @Test(arguments: [
    ("jane.doe@example.com", "Jane Doe"),
    ("Jean-Martin.Archer@example.com", "Jean-Martin Archer"),
    ("anne.marie.smith@example.com", "Anne Marie Smith"),
    ("jdoe@example.com", ""),
    ("jane.doe2@example.com", ""),
    ("jane.doe", ""),
    ("", ""),
  ])
  func nameFromEmail(email: String, name: String) {
    #expect(GitHubCoworkers.nameFromEmail(email) == name)
  }

  @Test func coworkers() {
    let got = GitHubCoworkers.coworkers(
      [
        .init(login: "zed", name: "Zed GitHub"), .init(login: "nobody", name: ""),
        .init(login: "adoe", name: "Alice Profile"),
      ],
      [.init(login: "zed", email: "zed.smith@example.com"), .init(login: "adoe", email: "adoe@example.com")])
    #expect(
      got == [
        .init(login: "zed", email: "zed.smith@example.com", name: "Zed Smith"),
        .init(login: "nobody", email: "", name: "nobody"),
        .init(login: "adoe", email: "adoe@example.com", name: "Alice Profile"),
      ])
  }

  @Test func coworkerGroupSortsByDescription() {
    let all: [GitHubCoworkers.Coworker] = [
      .init(login: "zed", email: "", name: "Zed Smith"), .init(login: "adoe", email: "", name: "alice Doe"),
    ]
    let got = GitHubCoworkers.group("GitHub - Coworkers", all) { $0.login }
    #expect(
      got
        == GeneratedGroup(
          name: "GitHub - Coworkers",
          unsorted: [.init(description: "alice Doe", text: "adoe"), .init(description: "Zed Smith", text: "zed")]))
  }

  @Test func coworkerGroupSkipsEmptyText() {
    let all: [GitHubCoworkers.Coworker] = [
      .init(login: "zed", email: "zed.smith@example.com", name: "Zed Smith"),
      .init(login: "bot", email: "", name: "bot"),
    ]
    let got = GitHubCoworkers.group("Email", all) { $0.email }
    #expect(got.snippets == [.init(description: "Zed Smith", text: "zed.smith@example.com")])
  }

  @Test func coworkerGroupDeduplicatesTexts() {
    let all: [GitHubCoworkers.Coworker] = [
      .init(login: "jane", email: "jane.doe@first.test", name: "Jane Doe"),
      .init(login: "jane", email: "jane.doe@first.test", name: "Jane Doe"),
      .init(login: "jane", email: "jane.doe@second.test", name: "Jane Doe"),
    ]
    #expect(
      GitHubCoworkers.group("Logins", all) { $0.login }.snippets == [.init(description: "Jane Doe", text: "jane")])
    #expect(
      GitHubCoworkers.group("Email", all) { $0.email }.snippets == [
        .init(description: "Jane Doe", text: "jane.doe@first.test"),
        .init(description: "Jane Doe", text: "jane.doe@second.test"),
      ])
  }

  @Test func generateWritesFilesPerOrganization() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    for stale in ["coworkers-github.yaml", "coworkers-email.yaml", "coworkers-github-left.yaml"] {
      try GeneratorFixture.write("{}", to: stale, in: directory)
    }
    try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory, github: githubFixture()))
    let expected: [String: GeneratedGroup] = [
      "coworkers-github-first.yaml": GeneratedGroup(
        name: "GitHub - Coworkers - first",
        unsorted: [.init(description: "Alice Smith", text: "alice"), .init(description: "Sam Shared", text: "shared")]),
      "coworkers-github-second.yaml": GeneratedGroup(
        name: "GitHub - Coworkers - second",
        unsorted: [.init(description: "Bob Jones", text: "bob"), .init(description: "Sam Shared", text: "shared")]),
      "coworkers-email-first.yaml": GeneratedGroup(
        name: "Email - first",
        unsorted: [
          .init(description: "Alice Smith", text: "alice.smith@first.test"),
          .init(description: "Sam Shared", text: "sam.shared@first.test"),
        ]),
      "coworkers-email-second.yaml": GeneratedGroup(
        name: "Email - second",
        unsorted: [
          .init(description: "Bob Jones", text: "bob.jones@second.test"),
          .init(description: "Sam Shared", text: "sam.shared@second.test"),
        ]),
    ]
    for (file, group) in expected {
      #expect(try GeneratorFixture.group(file, in: directory) == group)
    }
    #expect(try GeneratorFixture.files(in: directory) == expected.keys.sorted())
  }

  @Test func generateSkipsUsersWithoutOrganizations() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory, github: GitHubSource(orgs: { [] })))
    #expect(try GeneratorFixture.files(in: directory).isEmpty)
  }

  @Test(arguments: [
    ("discovery", "listing GitHub organizations:"),
    ("organization", "fetching second:"),
  ])
  func generateKeepsExistingFilesOnFailure(failure: String, message: String) throws {
    let unauthenticated = GitHubSource(orgs: { throw GeneratorError("authentication required") })
    let github = failure == "discovery" ? unauthenticated : githubFixture(failOrg: "second")
    let directory = try GeneratorFixture.temporaryDirectory()
    let previous = #"{"name":"Previous","snippets":[]}"#
    let files = ["coworkers-github-first.yaml", "coworkers-email-first.yaml"]
    for file in files {
      try GeneratorFixture.write(previous, to: file, in: directory)
    }
    let error = #expect(throws: GeneratorError.self) {
      try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory, github: github))
    }
    #expect(error?.description.contains(message) == true)
    for file in files {
      #expect(try GeneratorFixture.read(file, in: directory) == previous)
    }
  }

  @Test func generateRepositoriesWritesAFilePerOrganization() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-repositories-left.yaml", in: directory)
    try GeneratorFixture.write("{}", to: "github-repos-first.yaml", in: directory)
    try GitHubRepositories.generate(
      GeneratorFixture.context(directory: directory, github: perOrgFixture(repositories: ["First/zed", "First/api"])))
    #expect(
      try GeneratorFixture.group("github-repositories-first.yaml", in: directory)
        == GeneratedGroup(
          name: "GitHub - Repository - First",
          unsorted: [.init(description: "api", text: "First/api"), .init(description: "zed", text: "First/zed")]))
    #expect(try GeneratorFixture.files(in: directory) == ["github-repositories-first.yaml"])
  }

  @Test func generateRepositoriesKeepsExistingFilesOnFailure() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-repositories-first.yaml", in: directory)
    let error = #expect(throws: GeneratorError.self) {
      try GitHubRepositories.generate(GeneratorFixture.context(directory: directory, github: failingOrgFixture))
    }
    #expect(error?.description.contains("first") == true)
    #expect(try GeneratorFixture.read("github-repositories-first.yaml", in: directory) == "{}")
  }

  @Test func generateTeamsWritesAFilePerOrganization() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-teams-left.yaml", in: directory)
    try GitHubTeams.generate(
      GeneratorFixture.context(
        directory: directory,
        github: perOrgFixture(teams: [.init(slug: "platform", name: "Platform Team"), .init(slug: "api", name: "API")]))
    )
    #expect(
      try GeneratorFixture.group("github-teams-first.yaml", in: directory)
        == GeneratedGroup(
          name: "GitHub - Team - First",
          unsorted: [
            .init(description: "API", text: "@First/api"), .init(description: "Platform Team", text: "@First/platform"),
          ]))
    #expect(try GeneratorFixture.files(in: directory) == ["github-teams-first.yaml"])
  }

  @Test func generateTeamsKeepsExistingFilesOnFailure() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-teams-first.yaml", in: directory)
    let error = #expect(throws: GeneratorError.self) {
      try GitHubTeams.generate(GeneratorFixture.context(directory: directory, github: failingOrgFixture))
    }
    #expect(error?.description.contains("first") == true)
    #expect(try GeneratorFixture.read("github-teams-first.yaml", in: directory) == "{}")
  }
}
