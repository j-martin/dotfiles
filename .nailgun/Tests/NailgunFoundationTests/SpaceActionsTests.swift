import Foundation
import Testing

@testable import NailgunFoundation

/// Answers prompts from a script, failing on an unexpected one.
final class ScriptedPrompter: Prompter {
  var picks: [[Int]] = []
  var confirms: [Bool] = []
  var texts: [String] = []
  var asked: [String] = []
  var preselections: [Set<Int>] = []
  /// The outcomes of the picks offering keys, before `picks`.
  var outcomes: [PickOutcome] = []

  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    asked.append(title)
    preselections.append(preselected)
    guard !picks.isEmpty else {
      throw PromptCancelled("unexpected pick: \(title)")
    }
    return picks.removeFirst()
  }

  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  {
    guard !outcomes.isEmpty else {
      return .picked(try pick(title, items: items, multiple: multiple, preselected: preselected))
    }
    asked.append(title)
    preselections.append(preselected)
    return outcomes.removeFirst()
  }

  func text(_ title: String, initial: String) throws -> String {
    asked.append(title)
    guard !texts.isEmpty else {
      throw PromptCancelled("unexpected text: \(title)")
    }
    return texts.removeFirst()
  }

  func confirm(_ title: String, default: Bool) throws -> Bool {
    asked.append(title)
    guard !confirms.isEmpty else {
      throw PromptCancelled("unexpected confirm: \(title)")
    }
    return confirms.removeFirst()
  }
}

/// A temporary checkouts directory with git repositories and a spaces directory.
struct Workspace {
  let temp: TemporaryDirectory
  let settings: SpacesSettings

  init() throws {
    temp = try TemporaryDirectory()
    settings = SpacesSettings(root: temp.path + "/spaces", checkouts: temp.path + "/src")
  }

  /// Creates the repository `~/src/github.com/<name>` with one commit and returns it.
  func repository(_ name: String) throws -> LocalRepository {
    let path = try temp.directory("src/github.com/" + name)
    try Shell.run("git", ["-C", path, "init", "--quiet", "--initial-branch=main"])
    try Shell.run(
      "git", ["-C", path, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "--allow-empty", "-m", "i"])
    return LocalRepository(path: path, name: name)
  }

  func actions(_ prompter: Prompter) -> SpaceActions {
    return SpaceActions(settings: settings, prompter: prompter, report: { _ in })
  }

  /// Adds a worktree of `repository` in `space` as `directory` (its basename by default), on a branch named after the space
  /// and the directory, and returns the space once synced.
  func worktree(_ repository: LocalRepository, in space: Space, as directory: String? = nil) throws -> Space {
    let name = directory ?? (repository.name as NSString).lastPathComponent
    try SpaceGit.addWorktree(
      repository: repository.path, path: space.path + "/" + name, branch: space.directory + "/" + name)
    return try SpaceSync(settings: settings, report: { _ in }).syncLocal(space, store: SpaceStore(root: settings.root))
  }
}

@Suite struct SpaceActionsTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func createsTheDirectoryAndItsConfig() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix login", date: date, repositories: [])
    #expect(space.config.tasks == [SpaceTask(key: "PLT-1")])
    #expect(SpaceName.undated(space.directory) == "PLT-1-fix-login")
  }

  @Test func newSpacesAreWorkSpaces() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix login", date: date, repositories: [])
    #expect(space.config.type == .work)
  }

  @Test func addsAWorktreeOnATemplateBranch() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(
      space.config.repositories == [
        SpaceRepository(
          path: "infra-plt-1", repository: Paths.abbreviate(infra.path),
          branch: "fix/PLT-1/fix-login",
          ticket: "PLT-1")
      ])
  }

  @Test func addsASecondWorktreeOfARepoOnItsOwnBranch() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    let added = try actions.add(to: space, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(added.config.repositories.map(\.path) == ["infra-plt-1", "infra-plt-1-fix"])
    #expect(added.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login", "fix/PLT-1/fix-login-2"])
  }

  @Test func addsTwoWorktreesOfARepoAtOnceOnTheirOwnBranches() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-1 fix login", date: date,
      repositories: [RepositoryRequest(repository: infra), RepositoryRequest(repository: infra)], type: "fix")
    #expect(space.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login", "fix/PLT-1/fix-login-2"])
  }

  @Test func takesOverABranchCheckedOutElsewhereWhenAsked() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let elsewhere = workspace.temp.path + "/elsewhere"
    try Shell.run("git", ["-C", infra.path, "worktree", "add", "--quiet", "-b", "fix/PLT-1/fix-login", elsewhere])
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let space = try workspace.actions(prompter).create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(space.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login"])
    #expect(prompter.asked.last?.contains("fix/PLT-1/fix-login is checked out in") == true)
    #expect(prompter.preselections.last == [0])
    #expect(SpaceGit.branch(at: elsewhere) == nil)
  }

  @Test func usesAFreeNameForABranchCheckedOutElsewhereWhenAsked() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let elsewhere = workspace.temp.path + "/elsewhere"
    try Shell.run("git", ["-C", infra.path, "worktree", "add", "--quiet", "-b", "fix/PLT-1/fix-login", elsewhere])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let space = try workspace.actions(prompter).create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(space.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login-2"])
    #expect(SpaceGit.branch(at: elsewhere) == "fix/PLT-1/fix-login")
  }

  @Test func findsTheWorktreeOfABranch() {
    let porcelain =
      "worktree /src/a\nHEAD 1\nbranch refs/heads/main\n\nworktree /spaces/x/a\nHEAD 2\nbranch refs/heads/fix/y\n"
    #expect(SpaceGit.worktree(of: "fix/y", porcelain: porcelain) == "/spaces/x/a")
    #expect(SpaceGit.worktree(of: "main", porcelain: porcelain) == "/src/a")
    #expect(SpaceGit.worktree(of: "nope", porcelain: porcelain) == nil)
  }

  @Test func offersAFreeNameWhenABranchUnderItExists() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    try Shell.run("git", ["-C", infra.path, "branch", "fix/PLT-1/fix-login/allow-x"])
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let space = try workspace.actions(prompter).create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(space.config.repositories.map(\.branch) == ["fix/PLT-1/fix-login-2"])
    #expect(prompter.asked.last?.contains("the branch fix/PLT-1/fix-login/allow-x exists") == true)
  }

  @Test func reusesTheBranchStandingInTheWay() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    try Shell.run("git", ["-C", infra.path, "branch", "fix/PLT-1"])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let space = try workspace.actions(prompter).create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    #expect(space.config.repositories.map(\.branch) == ["fix/PLT-1"])
  }

  @Test func skipsTheRepositoryWhenAsked() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    try Shell.run("git", ["-C", infra.path, "branch", "fix/PLT-1"])
    let prompter = ScriptedPrompter()
    prompter.picks = [[3]]
    #expect(throws: SpaceStore.Failure.self) {
      try workspace.actions(prompter).create(
        typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: infra)], type: "fix")
    }
  }

  @Test func asksTheBranchTypeOnce() throws {
    let workspace = try Workspace()
    let prompter = ScriptedPrompter()
    prompter.confirms = [true]
    prompter.picks = [[1]]
    let repositories = [try workspace.repository("org/api"), try workspace.repository("org/web")].map {
      RepositoryRequest(repository: $0)
    }
    let space = try workspace.actions(prompter).create(typed: "thing", date: date, repositories: repositories)
    #expect(space.config.repositories.map(\.branch) == ["fix/thing", "fix/thing"])
  }

  @Test func picksTheTicketAmongTheSpaceTasks() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    var space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    space.config.tasks = [SpaceTask(key: "PLT-1"), SpaceTask(key: "PLT-2", title: "Add the logout")]
    let prompter = ScriptedPrompter()
    prompter.picks = [[0], [1]]
    let added = try workspace.actions(prompter).add(
      to: space, repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))])
    #expect(added.config.repositories.map(\.branch) == ["feat/PLT-2/add-the-logout"])
    #expect(added.config.repositories.map(\.path) == ["api-plt-2"])
  }

  @Test func asksTheTicketOfEachRepository() throws {
    let workspace = try Workspace()
    var space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix login", date: date, repositories: [])
    space.config.tasks = [SpaceTask(key: "PLT-1"), SpaceTask(key: "PLT-2", title: "Add the logout")]
    let prompter = ScriptedPrompter()
    prompter.confirms = [false]
    prompter.picks = [[0], [1]]
    let repositories = [try workspace.repository("org/api"), try workspace.repository("org/web")].map {
      RepositoryRequest(repository: $0)
    }
    let added = try workspace.actions(prompter).add(to: space, repositories: repositories, type: "fix")
    #expect(Set(added.config.repositories.compactMap(\.branch)) == ["fix/PLT-1/fix-login", "fix/PLT-2/add-the-logout"])
    #expect(prompter.asked.first == "Same ticket for every repository?")
  }

  @Test func addsADirectoryContextAndLinksIt() throws {
    let workspace = try Workspace()
    let notes = try workspace.temp.directory("notes/projectx")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    let added = try actions.addContext("notes/projectx", note: "Specs", to: space, base: workspace.temp.path)
    #expect(added.config.contexts == [SpaceContext(path: Paths.abbreviate(notes), note: "Specs")])
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: space.path + "/contexts/projectx") == notes)
  }

  @Test func addsAURLOnceKeepingItsNote() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    try actions.addContext("https://team.slack.com/archives/C1", note: "Channel", to: space)
    let added = try actions.addContext("https://team.slack.com/archives/C1", note: nil, to: space)
    #expect(added.config.contexts == [SpaceContext(url: "https://team.slack.com/archives/C1", note: "Channel")])
  }

  @Test func unignoresAURLAddedAgain() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8) + "contexts_ignored:\n  - https://x.io/a\n"
    try text.write(toFile: space.configPath, atomically: true, encoding: .utf8)
    let added = try actions.addContext("https://x.io/a", note: nil, to: space)
    #expect(added.config.contextsIgnored.isEmpty)
  }

  @Test func refusesAMissingDirectory() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    #expect(throws: SpaceStore.Failure.self) { try actions.addContext("nope", note: nil, to: space) }
  }

  @Test func appendsAPullRequestOnce() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    try actions.addPullRequest("https://github.com/org/api/pull/1", state: "draft", to: space)
    let added = try actions.addPullRequest("https://github.com/org/api/pull/1", state: "open", to: space)
    #expect(added.config.prs == [SpacePullRequest(url: "https://github.com/org/api/pull/1", state: "open")])
    #expect(try String(contentsOfFile: space.path + "/AGENTS.md", encoding: .utf8).contains("pull/1> (open)"))
  }

  @Test func syncSkipsASymlinkedRepository() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let created = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    try FileManager.default.createSymbolicLink(atPath: created.path + "/infra", withDestinationPath: infra.path)
    let space = try SpaceSync(settings: workspace.settings, report: { _ in }).syncLocal(
      created, store: SpaceStore(root: workspace.settings.root))
    #expect(space.config.repositories.isEmpty)
  }

  @Test func prefixesTheOrgOfRepositoriesSharingABasename() throws {
    let workspace = try Workspace()
    let repositories = [try workspace.repository("a/infra"), try workspace.repository("b/infra")].map {
      RepositoryRequest(repository: $0)
    }
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-2", date: date, repositories: repositories, type: "feat")
    #expect(space.config.repositories.map(\.path) == ["a-infra-plt-2", "b-infra-plt-2"])
  }

  @Test func createsTheSpaceOfATicketURLAsOfItsKey() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(
      typed: "https://acme.atlassian.net/browse/PLT-9", date: date, repositories: [])
    #expect(space.directory == SpaceName.directory(name: "PLT-9", date: date))
    #expect(space.config.tasks.map(\.key) == ["PLT-9"])
  }

  @Test func reusesTheScratchSpaceOfTheSameName() throws {
    let workspace = try Workspace()
    let first = try workspace.actions(ScriptedPrompter()).create(typed: "scratch notes", date: date, repositories: [])
    let second = try workspace.actions(ScriptedPrompter()).create(typed: "scratch notes", date: date, repositories: [])
    #expect(second.path == first.path)
  }

  @Test func failsOnAnotherSpaceOfTheSameName() throws {
    let workspace = try Workspace()
    _ = try workspace.actions(ScriptedPrompter()).create(typed: "notes", date: date, repositories: [])
    #expect(throws: SpaceStore.Failure.self) {
      try workspace.actions(ScriptedPrompter()).create(typed: "notes", date: date, repositories: [])
    }
  }

  @Test func opensTheSpaceAlreadyHoldingTheTicket() throws {
    let workspace = try Workspace()
    let first = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-3 one", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let second = try workspace.actions(prompter).create(typed: "PLT-3 two", date: date, repositories: [])
    #expect(second.path == first.path)
  }

  @Test func syncKeepsCommentsAndOtherKeys() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "thing", date: date, repositories: [])
    let text = "# mine\nname: Mine # keep\nrepositories: []\n"
    try text.write(toFile: space.configPath, atomically: true, encoding: .utf8)
    _ = try actions.add(to: space, repositories: [RepositoryRequest(repository: infra)], type: "feat")
    let written = try String(contentsOfFile: space.configPath, encoding: .utf8)
    #expect(written.hasPrefix("# mine\nname: Mine # keep\nrepositories:\n  - path: infra-thing\n"))
  }

  @Test func syncLinksDirectoryContexts() throws {
    let workspace = try Workspace()
    let notes = try workspace.temp.directory("notes/projectx")
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    try "contexts:\n  - \(notes)\n  - https://x.slack.com/archives/C1\n".write(
      toFile: space.configPath, atomically: true, encoding: .utf8)
    try SpaceSync(settings: workspace.settings).syncLocal(space, store: SpaceStore(root: workspace.settings.root))
    let link = try FileManager.default.destinationOfSymbolicLink(atPath: space.path + "/contexts/projectx")
    #expect(link == notes)
  }

  @Test func syncRemovesUnlistedContextLinks() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    try workspace.temp.directory("spaces/\(space.directory)/contexts")
    try workspace.temp.link("spaces/\(space.directory)/contexts/old", to: "/tmp")
    try SpaceSync(settings: workspace.settings).syncLocal(space, store: SpaceStore(root: workspace.settings.root))
    #expect(!FileManager.default.fileExists(atPath: space.path + "/contexts"))
  }

  @Test func namesClashingContextLinksAfterTheirParent() {
    let links = SpaceSync.contextLinks(
      [SpaceContext(path: "/a/notes/x"), SpaceContext(path: "/b/docs/x")], base: "/")
    #expect(links.map(\.name) == ["x", "x-docs"])
  }

  @Test func listsTheClones() throws {
    let workspace = try Workspace()
    _ = try workspace.repository("org/infra")
    try workspace.temp.directory("src/spaces/20261205-a/infra-PLT-1/.git")
    #expect(LocalRepositories.list(checkouts: workspace.settings.checkouts).map(\.name) == ["org/infra"])
  }
}

@Suite struct ArgumentsTests {
  @Test func aShortFlagStandsForItsLongOne() throws {
    let arguments = try Arguments(["-a", "PLT-1", "-x", "--", "-a"], valued: [], short: ["a": "all"])
    #expect(arguments.flag("all"))
    #expect(arguments.positionals == ["PLT-1", "-x", "-a"])
  }

  @Test func withoutShortFlagsADashLetterIsAPositional() throws {
    let arguments = try Arguments(["-a"], valued: [])
    #expect(!arguments.flag("all"))
    #expect(arguments.positionals == ["-a"])
  }

  @Test func collectsRepeatedOptions() throws {
    let arguments = try Arguments(["x", "--repository", "a", "--repository=b", "--json"], valued: ["repository"])
    #expect(arguments.values("repository") == ["a", "b"])
  }

  @Test func readsTheShortNamesOfOptions() throws {
    let arguments = try Arguments(["--repo", "a", "--repository", "b", "--no-repos"], valued: ["repository"])
    #expect(arguments.values("repository") == ["a", "b"])
    #expect(arguments.flag("no-repositories"))
  }

  @Test func keepsPositionals() throws {
    #expect(try Arguments(["PLT-1", "--json", "fix"], valued: []).positionals == ["PLT-1", "fix"])
  }

  @Test func readsFlags() throws {
    #expect(try Arguments(["--json"], valued: []).flag("json"))
  }

  @Test func failsWithoutAValue() {
    #expect(throws: Arguments.Failure.self) {
      try Arguments(["--repository"], valued: ["repository"])
    }
  }
}

@Suite struct SpacesSettingsTests {
  @Test func privateSubKeysWin() throws {
    let temp = try TemporaryDirectory()
    let shared = try temp.file("public.yaml", "spaces:\n  branch: \"{type}/{title}\"\n  branchTitleLength: 30\n")
    let mine = try temp.file("private.yaml", "spaces:\n  branchTitleLength: 40\n")
    let settings = SpacesSettings.load(paths: [shared, mine])
    #expect(settings == SpacesSettings(branch: "{type}/{title}", branchTitleLength: 40))
  }

  @Test func defaultsToJira() {
    #expect(SpacesSettings.load(paths: []).defaultTracker == "jira")
  }

  @Test func readsIntakeInstructionsFromPrivateSettings() throws {
    let temp = try TemporaryDirectory()
    let mine = try temp.file(
      "private.yaml",
      "spaces:\n  intakeInstructions: |\n    Draft tickets in project ACME.\n")
    let settings = SpacesSettings.load(paths: [mine])
    #expect(settings.intakeInstructions == "Draft tickets in project ACME.\n")
  }
}

@Suite struct NonInteractivePrompterTests {
  @Test func terminalPrompterFailsImmediatelyWhenNotInteractive() {
    let prompter = TerminalPrompter(interactive: { false })
    do {
      _ = try prompter.text("Title", initial: "x")
      Issue.record("expected PromptCancelled")
    } catch let cancelled as PromptCancelled {
      #expect(cancelled.isNoTerminal)
    } catch {
      Issue.record("unexpected error: \(error)")
    }
    do {
      _ = try prompter.confirm("Continue?", default: true)
      Issue.record("expected PromptCancelled")
    } catch let cancelled as PromptCancelled {
      #expect(cancelled.isNoTerminal)
    } catch {
      Issue.record("unexpected error: \(error)")
    }
    do {
      _ = try prompter.pickOne("Pick", items: ["a", "b"])
      Issue.record("expected PromptCancelled")
    } catch let cancelled as PromptCancelled {
      #expect(cancelled.isNoTerminal)
    } catch {
      Issue.record("unexpected error: \(error)")
    }
  }

  @Test func checksOutTheDefaultBranchOfARepositoryNamedLikeTheSpace() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let branch = try #require(SpaceGit.branch(at: infra.path))
    let prompter = ScriptedPrompter()
    prompter.picks = [[0], [0]]
    let space = try workspace.actions(prompter).create(
      typed: "infra", date: Date(), repositories: [RepositoryRequest(repository: infra)])
    #expect(prompter.asked.first == "Branch type")
    #expect(space.config.repositories.map(\.branch) == [branch])
    #expect(space.config.repositories.map(\.path) == [branch])
    #expect(SpaceGit.branch(at: infra.path) == nil)
  }

  @Test func namesTheWorktreeOfARepositoryNamedLikeTheSpaceAfterItsBranch() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    let space = try workspace.actions(prompter).create(
      typed: "infra", date: Date(), repositories: [RepositoryRequest(repository: infra)])
    #expect(space.config.repositories.map(\.branch) == ["\(BranchTemplate.types[1])/infra"])
    #expect(space.config.repositories.map(\.path) == ["\(BranchTemplate.types[1])-infra"])
  }

  @Test func namesADirectoryAfterTheBranchAlone() {
    #expect(WorktreeName.directory(branch: "main", taken: []) == "main")
    #expect(WorktreeName.directory(branch: "feat/login", taken: ["feat-login"]) == "feat-login-2")
  }

  @Test func branchChoicesUseDefaultsWithoutPromptingWhenNotInteractive() throws {
    let temp = try TemporaryDirectory()
    let settings = SpacesSettings(root: temp.path)
    let actions = SpaceActions(
      settings: settings, prompter: TerminalPrompter(interactive: { false }), report: { _ in })
    var config = SpaceConfig()
    config.tasks = [SpaceTask(key: "PLT-1"), SpaceTask(key: "PLT-2")]
    let space = Space(path: temp.path + "/20261216-PLT-1-fix", config: config)
    let repositories = [
      RepositoryRequest(repository: LocalRepository(path: "/src/org/api", name: "org/api")),
      RepositoryRequest(repository: LocalRepository(path: "/src/org/web", name: "org/web")),
    ]
    let choices = try actions.branchChoices(for: repositories, in: space, givenType: nil)
    #expect(choices["org/api"] == BranchChoice(type: "feat", ticket: "PLT-1"))
    #expect(choices["org/web"] == BranchChoice(type: "feat", ticket: "PLT-1"))
  }
}
