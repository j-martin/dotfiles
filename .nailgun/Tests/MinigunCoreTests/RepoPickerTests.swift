import Foundation
import Testing
import Yams

@testable import MinigunCore

@Suite struct FavoriteReposFileTests {
  private func favorites(_ text: String) throws -> [String] {
    let temp = try TemporaryFolder()
    var errors: [String] = []
    let settings = SpacesSettings.load(paths: [try temp.file("nailgun.yaml", text)]) { path, error in
      errors.append("\(path): \(error)")
    }
    #expect(errors.isEmpty)
    return settings.favoriteRepos
  }

  @Test func writesThemToAnEmptyFile() throws {
    #expect(
      try favorites(SpacesSettingsFile.setList("favoriteRepos", to: ["org/a", "org/b"], in: "")) == ["org/a", "org/b"])
  }

  @Test func replacesTheListKeepingTheRest() throws {
    let text = SpacesSettingsFile.setList(
      "favoriteRepos", to: ["org/c"],
      in: "# mine\nspaces:\n  favoriteRepos:\n    - org/a\n    - org/b\n  branchTitleLength: 40\nother: 1\n")
    #expect(try favorites(text) == ["org/c"])
    #expect(text.hasPrefix("# mine\n"))
    #expect(text.contains("branchTitleLength: 40"))
    #expect(text.hasSuffix("other: 1\n"))
  }

  @Test func replacesAnInlineList() throws {
    let text = SpacesSettingsFile.setList("favoriteRepos", to: ["org/c"], in: "spaces:\n  favoriteRepos: [org/a]\n")
    #expect(try favorites(text) == ["org/c"])
  }

  @Test func removesTheKeyWithoutFavorites() throws {
    let text = SpacesSettingsFile.setList(
      "favoriteRepos", to: [], in: "spaces:\n  favoriteRepos:\n    - org/a\n  branchTitleLength: 40\n")
    #expect(text == "spaces:\n  branchTitleLength: 40\n")
  }

  @Test func mergesTheFavoritesOfEachFile() throws {
    let temp = try TemporaryFolder()
    let shared = try temp.file("public.yaml", "spaces:\n  favoriteRepos: [org/a, org/b]\n")
    let mine = try temp.file("private.yaml", "spaces:\n  favoriteRepos:\n    - org/b\n    - org/c\n")
    #expect(SpacesSettings.load(paths: [shared, mine]).favoriteRepos == ["org/a", "org/b", "org/c"])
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
  @Test func listsFavoritesThenClonesThenGitHubEachOnce() {
    let rows = RepoPicker.rows(
      favorites: ["org/infra"],
      clones: [LocalRepo(path: "/src/org/infra", name: "org/infra"), LocalRepo(path: "/src/org/web", name: "org/web")],
      gitHubRepos: ["org/web", "org/api", "org/gone"], exclude: ["org/gone"])
    #expect(rows.map(\.label) == ["★ org/infra", "org/web  · cloned", "org/api"])
  }

  @Test func togglesAFavorite() {
    #expect(RepoPicker.toggled("org/b", in: ["org/a"]) == ["org/a", "org/b"])
    #expect(RepoPicker.toggled("org/a", in: ["org/a", "org/b"]) == ["org/b"])
  }

  private func picker(
    _ workspace: Workspace, _ prompter: ScriptedPrompter, favorites: [String] = [],
    saved: @escaping ([String]) -> Void = { _ in }
  ) -> RepoPicker {
    var settings = workspace.settings
    settings.favoriteRepos = favorites
    return RepoPicker(
      settings: settings, prompter: prompter, report: { _ in }, gitHubRepos: [], saveFavorites: { saved($0) })
  }

  @Test func picksTheMarkedRepos() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    _ = try workspace.repo("org/web")
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    #expect(try picker(workspace, prompter).pick() == [RepoRequest(repo: infra)])
    #expect(prompter.asked == ["Repos"])
  }

  @Test func savesAFavoriteThenAsksAgainKeepingTheMarks() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let web = try workspace.repo("org/web")
    let prompter = ScriptedPrompter()
    prompter.outcomes = [.key("f", highlighted: 1, marked: [0]), .picked([0, 1])]
    var saved: [[String]] = []
    let requests = try picker(workspace, prompter, saved: { saved.append($0) }).pick()
    #expect(saved == [["org/web"]])
    #expect(prompter.preselections == [[], [1]])
    #expect(requests == [RepoRequest(repo: web), RepoRequest(repo: infra)])
  }

  @Test func keepsTheCheckoutOfARepoGivenAsAPath() throws {
    let workspace = try Workspace()
    let path = try workspace.temp.folder("elsewhere/tool")
    let row = RepoPicker.Row(repo: "elsewhere/tool", source: "cloned", path: path)
    let requests = try picker(workspace, ScriptedPrompter()).resolve([row], clones: [])
    #expect(requests == [RepoRequest(repo: LocalRepo(path: path, name: "elsewhere/tool"))])
  }
}

@Suite struct DropsGroupsTests {
  @Test func syncRemovesTheGroupsOfASpace() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: Date(), repos: [])
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
    try (text + "groups:\n  - Infra\n").write(toFile: space.configPath, atomically: true, encoding: .utf8)
    try SpaceSync(settings: workspace.settings, report: { _ in }).syncLocal(space, store: actions.store)
    #expect(!(try String(contentsOfFile: space.configPath, encoding: .utf8)).contains("groups"))
  }
}
