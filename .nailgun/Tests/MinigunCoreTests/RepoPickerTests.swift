import Foundation
import Testing
import Yams

@testable import MinigunCore

@Suite struct RepoGroupsTests {
  let groups = [
    RepoGroup(title: "Infra", repos: [RepoGroup.Member(repo: "org/infra"), RepoGroup.Member(repo: "org/charts")]),
    RepoGroup(
      title: "Platform",
      repos: [RepoGroup.Member(repo: "org/docs", kind: .symlink), RepoGroup.Member(repo: "org/infra")],
      groups: ["Infra", "Platform"]),
  ]

  @Test func decodesStringsAndObjects() throws {
    let yaml = "title: Infra\nrepos:\n  - org/infra\n  - {repo: org/docs, kind: symlink}\n"
    let group = try YAMLDecoder().decode(RepoGroup.self, from: yaml)
    #expect(group.repos == [RepoGroup.Member(repo: "org/infra"), RepoGroup.Member(repo: "org/docs", kind: .symlink)])
  }

  @Test func expandsIncludedGroupsOnceUnderTheTitlePicked() {
    let expanded = RepoGroups.expand(["Platform"], in: groups)
    #expect(
      expanded == [
        RepoGroups.Expanded(repo: "org/docs", kind: .symlink, group: "Platform"),
        RepoGroups.Expanded(repo: "org/infra", kind: .worktree, group: "Platform"),
        RepoGroups.Expanded(repo: "org/charts", kind: .worktree, group: "Platform"),
      ])
  }

  @Test func ignoresUnknownTitles() {
    #expect(RepoGroups.expand(["Nope"], in: groups).isEmpty)
  }

  @Test func mergesByTitleLaterWinning() {
    let mine = RepoGroup(title: "Infra", repos: [RepoGroup.Member(repo: "org/terraform")])
    let merged = RepoGroups.merge([groups, [mine]])
    #expect(merged.map(\.title) == ["Infra", "Platform"])
    #expect(merged[0] == mine)
  }

  let saved = RepoGroup(
    title: "New", repos: [RepoGroup.Member(repo: "org/a"), RepoGroup.Member(repo: "org/b", kind: .symlink)])

  private func settings(_ text: String) throws -> SpacesSettings {
    let temp = try TemporaryFolder()
    var errors: [String] = []
    let settings = SpacesSettings.load(paths: [try temp.file("nailgun.yaml", text)]) { path, error in
      errors.append("\(path): \(error)")
    }
    #expect(errors.isEmpty)
    return settings
  }

  private func groupTitles(_ text: String) throws -> [String] {
    return try settings(text).repoGroups.map(\.title)
  }

  @Test func appendsToAnEmptyFile() throws {
    let text = RepoGroups.append(saved, to: "")
    #expect(try groupTitles(text) == ["New"])
    #expect(try settings(text).repoGroups == [saved])
  }

  @Test func appendsAfterOtherSettings() throws {
    let text = RepoGroups.append(saved, to: "# mine\nclipboard:\n  max: 3\n")
    #expect(text.hasPrefix("# mine\nclipboard:\n  max: 3\n"))
    #expect(try groupTitles(text) == ["New"])
  }

  @Test func replacesAnEmptySpacesMapping() throws {
    #expect(try groupTitles(RepoGroups.append(saved, to: "spaces: {}\n")) == ["New"])
  }

  @Test func addsTheKeyToSpaces() throws {
    let text = RepoGroups.append(saved, to: "spaces:\n  branchTitleLength: 40\nother: 1\n")
    #expect(try groupTitles(text) == ["New"])
    #expect(try settings(text).branchTitleLength == 40)
    #expect(text.hasSuffix("other: 1\n"))
  }

  @Test func replacesAnEmptyList() throws {
    #expect(try groupTitles(RepoGroups.append(saved, to: "spaces:\n  repoGroups: []\n")) == ["New"])
  }

  @Test func appendsAtTheEndOfTheList() throws {
    let text = RepoGroups.append(
      saved,
      to:
        "spaces:\n  repoGroups:\n    # infra\n    - title: Infra\n      repos: [org/infra]\n\n  branchTitleLength: 40\n"
    )
    #expect(try groupTitles(text) == ["Infra", "New"])
    #expect(text.contains("# infra"))
    #expect(try settings(text).branchTitleLength == 40)
  }
}

@Suite struct GitCloneTests {
  @Test func readsABareNameInTheDefaultOrg() {
    #expect(
      GitClone.target("infra", defaultOrg: "org")
        == GitClone.Target(path: "github.com/org/infra", url: "git@github.com:org/infra"))
  }

  @Test(arguments: ["/tmp/org/infra", "./org/infra", "~/org/infra", "file:///tmp/org/infra"])
  func ignoresLocalPaths(_ path: String) {
    #expect(GitClone.target(path, defaultOrg: nil) == nil)
  }

  @Test func needsAnOrgForABareName() {
    #expect(GitClone.target("infra", defaultOrg: nil) == nil)
  }

  @Test(arguments: [
    "org/infra", "github.com/org/infra", "https://github.com/org/infra", "https://github.com/org/infra.git",
    "git@github.com:org/infra.git", "https://github.com/org/infra/pull/12",
  ])
  func readsReferences(_ reference: String) {
    #expect(GitClone.target(reference, defaultOrg: nil)?.path == "github.com/org/infra")
  }

  @Test func namesTheOrgAndRepo() {
    #expect(GitClone.target("org/infra", defaultOrg: nil)?.name == "org/infra")
  }

  @Test func keepsAnExistingClone() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/infra")
    let target = try #require(GitClone.target("org/infra", defaultOrg: nil))
    let result = GitClone.clone([target], checkouts: workspace.settings.checkouts)
    #expect(result.folders == [target.path: repo.path])
    #expect(result.failures.isEmpty)
  }

  @Test func reportsAFailedClone() throws {
    let workspace = try Workspace()
    let target = GitClone.Target(path: "github.com/org/none", url: workspace.temp.path + "/missing")
    let result = GitClone.clone([target], checkouts: workspace.settings.checkouts)
    #expect(result.folders.isEmpty)
    #expect(result.failures.count == 1)
  }
}

@Suite struct RepoPickerTests {
  let groups = [RepoGroup(title: "Infra", repos: [RepoGroup.Member(repo: "org/infra")])]

  @Test func listsGroupsThenClonesThenGitHubEachOnce() {
    let rows = RepoPicker.rows(
      picked: RepoGroups.expand(["Infra"], in: groups), offered: [],
      clones: [LocalRepo(path: "/src/org/infra", name: "org/infra"), LocalRepo(path: "/src/org/web", name: "org/web")],
      gitHubRepos: ["org/web", "org/api", "org/gone"], exclude: ["org/gone"])
    #expect(rows.map(\.label) == ["org/infra  · Infra", "org/web  · cloned", "org/api"])
  }

  private func picker(_ workspace: Workspace, _ prompter: ScriptedPrompter, saved: @escaping (RepoGroup) -> Void)
    -> RepoPicker
  {
    var settings = workspace.settings
    settings.repoGroups = groups
    return RepoPicker(
      settings: settings, prompter: prompter, report: { _ in }, gitHubRepos: [], saveGroup: { saved($0) })
  }

  @Test func picksAGroupThenItsMarkedRepos() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    _ = try workspace.repo("org/web")
    let prompter = ScriptedPrompter()
    prompter.picks = [[0], [0]]
    let selection = try picker(workspace, prompter, saved: { _ in }).pick()
    #expect(selection.groups == ["Infra"])
    #expect(selection.requests == [RepoRequest(repo: infra, kind: .worktree)])
    #expect(prompter.asked.count == 2)
  }

  @Test func keepsTheCheckoutOfARepoGivenAsAPath() throws {
    let workspace = try Workspace()
    let path = try workspace.temp.folder("elsewhere/tool")
    let row = RepoPicker.Row(repo: "elsewhere/tool", kind: .worktree, source: "cloned", path: path)
    let requests = try picker(workspace, ScriptedPrompter(), saved: { _ in }).resolve([row], clones: [])
    #expect(requests == [RepoRequest(repo: LocalRepo(path: path, name: "elsewhere/tool"))])
  }

  @Test func offersToSaveANewSelection() throws {
    let workspace = try Workspace()
    _ = try workspace.repo("org/infra")
    _ = try workspace.repo("org/web")
    let prompter = ScriptedPrompter()
    prompter.picks = [[], [0, 1]]
    prompter.confirms = [true]
    prompter.texts = ["Both"]
    var saved: [RepoGroup] = []
    let selection = try picker(workspace, prompter, saved: { saved.append($0) }).pick()
    #expect(selection.requests.count == 2)
    #expect(saved.map(\.title) == ["Both"])
    #expect(saved.first?.repos.count == 2)
  }
}

@Suite struct SpacesSettingsGroupsTests {
  @Test func mergesGroupsOfEachFile() throws {
    let temp = try TemporaryFolder()
    let shared = try temp.file("public.yaml", "spaces:\n  repoGroups:\n    - title: A\n    - title: B\n")
    let mine = try temp.file("private.yaml", "spaces:\n  repoGroups:\n    - title: B\n      repos: [org/b]\n")
    let settings = SpacesSettings.load(paths: [shared, mine])
    #expect(settings.repoGroups.map(\.title) == ["A", "B"])
    #expect(settings.repoGroups[1].repos == [RepoGroup.Member(repo: "org/b")])
  }
}

@Suite struct RecordGroupsTests {
  @Test func addsNewGroupsToTheSpace() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: Date(), repos: [])
    try actions.record(groups: ["Infra"], in: space)
    try actions.record(groups: ["Infra", "Web"], in: space)
    #expect(SpaceStore(root: workspace.settings.root).load(space.path).config.groups == ["Infra", "Web"])
  }
}
