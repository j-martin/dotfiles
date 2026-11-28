import Foundation
import Testing

@testable import NailgunCore

/// Answers like a `gh` whose organizations are first and second, failing for `failOrg`.
private func githubFixture(failOrg: String = "") -> FakeCommand {
  return { arguments in
    if arguments.hasPrefix("org list") {
      return "first\nsecond\n"
    }
    guard arguments.hasPrefix("api graphql") else {
      throw GeneratorError("unexpected command: \(arguments)")
    }
    let org = arguments.firstMatch(of: /org=(\S+)/).map { String($0.1) } ?? ""
    let kind = arguments.contains("membersWithRole") ? "members" : "identities"
    if org == failOrg {
      throw GeneratorError("permission denied")
    }
    switch "\(org):\(kind)" {
    case "first:members":
      return #"{"login":"alice","name":"Alice Profile"}"# + "\n" + #"{"login":"shared","name":"Sam Profile"}"#
    case "first:identities":
      return #"{"login":"alice","email":"alice.smith@first.test"}"# + "\n"
        + #"{"login":"shared","email":"sam.shared@first.test"}"#
    case "second:members":
      return #"{"login":"bob","name":"Bob Profile"}"# + "\n" + #"{"login":"shared","name":"Sam Profile"}"#
    case "second:identities":
      return #"{"login":"bob","email":"bob.jones@second.test"}"# + "\n"
        + #"{"login":"shared","email":"sam.shared@second.test"}"#
    default:
      throw GeneratorError("unexpected query: \(arguments)")
    }
  }
}

/// Answers like a `gh` whose organizations are First and empty, with `First` answered by `first`.
private func perOrgFixture(_ endpoint: String, first: String) -> FakeCommand {
  return { arguments in
    switch arguments {
    case "org list --limit 100": return "First\nempty\n"
    case _ where arguments.hasPrefix("api --paginate orgs/First/\(endpoint)?per_page=100 "): return first
    case _ where arguments.hasPrefix("api --paginate orgs/empty/\(endpoint)?per_page=100 "): return ""
    default: throw GeneratorError("unexpected arguments: \(arguments)")
    }
  }
}

/// Answers like a `gh` whose only organization is first, failing every other call.
private let failingOrgFixture: FakeCommand = { arguments in
  if arguments == "org list --limit 100" {
    return "first\n"
  }
  throw GeneratorError("permission denied")
}

@Suite struct GeneratorGitHubTests {
  @Test func listOrgs() throws {
    let context = GeneratorFixture.context { arguments in
      #expect(arguments == "org list --limit 100")
      return "first\r\nsecond\n"
    }
    #expect(try GitHubCoworkers.listOrgs(context) == ["first", "second"])
  }

  @Test func listOrgsExpandsFullLists() throws {
    let all = (0...100).map { String(format: "org-%03d", $0) }
    let context = GeneratorFixture.context { arguments in
      switch arguments {
      case "org list --limit 100": return all.prefix(100).joined(separator: "\n") + "\n"
      case "org list --limit 200": return all.joined(separator: "\n") + "\n"
      default: throw GeneratorError("unexpected arguments: \(arguments)")
      }
    }
    #expect(try GitHubCoworkers.listOrgs(context) == all)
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
    try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory, githubFixture()))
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
    try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory) { _ in "" })
    #expect(try GeneratorFixture.files(in: directory).isEmpty)
  }

  @Test(arguments: [
    ("discovery", "listing GitHub organizations:"),
    ("organization", "fetching second:"),
  ])
  func generateKeepsExistingFilesOnFailure(failure: String, message: String) throws {
    let unauthenticated: FakeCommand = { _ in throw GeneratorError("authentication required") }
    let command = failure == "discovery" ? unauthenticated : githubFixture(failOrg: "second")
    let directory = try GeneratorFixture.temporaryDirectory()
    let previous = #"{"name":"Previous","snippets":[]}"#
    let files = ["coworkers-github-first.yaml", "coworkers-email-first.yaml"]
    for file in files {
      try GeneratorFixture.write(previous, to: file, in: directory)
    }
    let error = #expect(throws: GeneratorError.self) {
      try GitHubCoworkers.generate(GeneratorFixture.context(directory: directory, command))
    }
    #expect(error?.description.contains(message) == true)
    for file in files {
      #expect(try GeneratorFixture.read(file, in: directory) == previous)
    }
  }

  @Test func generateReposWritesAFilePerOrganization() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-repos-left.yaml", in: directory)
    try GitHubRepos.generate(
      GeneratorFixture.context(directory: directory, perOrgFixture("repos", first: "First/zed\nFirst/api\n")))
    #expect(
      try GeneratorFixture.group("github-repos-first.yaml", in: directory)
        == GeneratedGroup(
          name: "GitHub - Repo - First",
          unsorted: [.init(description: "api", text: "First/api"), .init(description: "zed", text: "First/zed")]))
    #expect(try GeneratorFixture.files(in: directory) == ["github-repos-first.yaml"])
  }

  @Test func generateReposKeepsExistingFilesOnFailure() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-repos-first.yaml", in: directory)
    let error = #expect(throws: GeneratorError.self) {
      try GitHubRepos.generate(GeneratorFixture.context(directory: directory, failingOrgFixture))
    }
    #expect(error?.description.contains("first") == true)
    #expect(try GeneratorFixture.read("github-repos-first.yaml", in: directory) == "{}")
  }

  @Test func generateTeamsWritesAFilePerOrganization() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    try GeneratorFixture.write("{}", to: "github-teams-left.yaml", in: directory)
    try GitHubTeams.generate(
      GeneratorFixture.context(
        directory: directory, perOrgFixture("teams", first: "platform\tPlatform Team\napi\tAPI\n")))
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
      try GitHubTeams.generate(GeneratorFixture.context(directory: directory, failingOrgFixture))
    }
    #expect(error?.description.contains("first") == true)
    #expect(try GeneratorFixture.read("github-teams-first.yaml", in: directory) == "{}")
  }

  @Test func parseTeamsDefaultsTheNameToTheSlug() {
    #expect(
      GitHubTeams.parse("platform\tPlatform Team\r\nbare\t\n\n")
        == [.init(slug: "platform", name: "Platform Team"), .init(slug: "bare", name: "bare")])
  }
}
