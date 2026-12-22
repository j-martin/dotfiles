import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceCdTests {
  private let space = Space(
    path: "/spaces/20261215-PLT-1-fix-login",
    config: SpaceConfig(
      repositories: [
        SpaceRepository(path: "api-plt-1", repository: "~/src/github.com/org/api", branch: "feat/PLT-1/fix-login"),
        SpaceRepository(path: "infra-plt-1", repository: "~/src/github.com/org/infra"),
      ],
      prs: [
        SpacePullRequest(
          url: "https://github.com/org/api/pull/12", state: "open", title: "Fix the login",
          branch: "feat/PLT-1/fix-login"),
        SpacePullRequest(url: "https://github.com/org/web/pull/3", state: "merged", branch: "feat/PLT-1/fix-login"),
      ]))

  @Test func listsTheRootFirstThenTheRepositoriesByNameOnly() {
    let choices = SpaceCd.choices(in: space)
    #expect(
      choices.map(\.path) == [
        "/spaces/20261215-PLT-1-fix-login", "/spaces/20261215-PLT-1-fix-login/api-plt-1",
        "/spaces/20261215-PLT-1-fix-login/infra-plt-1",
      ])
    #expect(choices.map(\.label) == ["⏎ PLT-1-fix-login (the space root)", "api-plt-1", "infra-plt-1"])
    #expect(choices[0].key == SpaceCd.rootKey(of: space))
  }

  @Test func offersOnlyTheRepositoriesInTheSpaceItStartedIn() {
    #expect(SpaceCd.offered(in: space, withRoot: true) == [0, 1, 2])
    #expect(SpaceCd.offered(in: space, withRoot: false) == [1, 2])
    #expect(SpaceCd.offered(in: Space(path: "/spaces/empty", config: SpaceConfig()), withRoot: false) == [0])
  }

  @Test func switchesInHerdrByDefaultFromAHerdrTerminal() {
    #expect(SpaceCd.switches(flag: false, noSwitch: false, terminal: "t1", herdrRunning: true))
    #expect(!SpaceCd.switches(flag: false, noSwitch: true, terminal: "t1", herdrRunning: true))
    #expect(!SpaceCd.switches(flag: false, noSwitch: false, terminal: nil, herdrRunning: true))
    #expect(!SpaceCd.switches(flag: false, noSwitch: false, terminal: "t1", herdrRunning: false))
    #expect(SpaceCd.switches(flag: true, noSwitch: false, terminal: nil, herdrRunning: true))
  }

  @Test func theFilesWithTheirDirectoriesEachBeforeWhatItHolds() {
    #expect(
      SpaceCd.tree(of: ["README.md", "Sources/App/main.swift", "Sources/App/Views/a.swift", "docs/x.md"])
        == [
          "README.md", "Sources/", "Sources/App/", "Sources/App/Views/", "Sources/App/Views/a.swift",
          "Sources/App/main.swift", "docs/", "docs/x.md",
        ])
  }

  @Test func theDirectoryPickedThenItsDirectoriesAndFilesEachByItsPathFromThere() {
    let api = space.path + "/api-plt-1"
    let choices = SpaceCd.choices(in: space)
    let files = SpaceCd.files(from: choices[1], rootChoice: false, of: space, switching: false) {
      arguments, directory in
      arguments.first == "ls-files" && directory == api ? "a/b.swift\nc.md" : nil
    }
    #expect(files == [.cd(api), .cd(api + "/a"), .open(api + "/a/b.swift"), .open(api + "/c.md")])
    #expect(
      files.map { SpaceCd.label($0, in: space, base: api) } == ["⏎ cd \(api)", "▸ a/", "  a/b.swift", "  c.md"])
    let fromRoot = SpaceCd.files(from: choices[0], rootChoice: true, of: space, switching: true) { _, directory in
      directory == api ? "a/b.swift" : ""
    }
    #expect(
      fromRoot == [
        .show(space.root), .show(api), .show(api + "/a"), .open(api + "/a/b.swift"), .show(space.path + "/infra-plt-1"),
      ])
  }

  @Test func ordersTheFilesLatestModifiedFirstTheirDirectoriesByTheirLatestFile() {
    let at = { (seconds: Double) in Date(timeIntervalSince1970: seconds) }
    let dates = ["/r/a/old.swift": at(1), "/r/a/new.swift": at(5), "/r/c.md": at(3)]
    let files: [SpaceCd.Go] = [
      .cd("/r"), .cd("/r/a"), .open("/r/a/old.swift"), .open("/r/a/new.swift"), .open("/r/c.md"),
    ]
    let ordered = SpaceCd.byModification(files) { dates[$0] }
    #expect(
      ordered.map(\.go) == [.cd("/r"), .cd("/r/a"), .open("/r/a/new.swift"), .open("/r/c.md"), .open("/r/a/old.swift")])
    #expect(ordered.map(\.modified) == [at(5), at(5), at(5), at(3), at(1)])
  }

  @Test func putsTheLatestFirstThoseWithoutActivityLast() {
    let at = { (seconds: Double) in Date(timeIntervalSince1970: seconds) }
    #expect(SpaceCd.latestFirst([at(1), nil, at(3), at(1)]) == [2, 0, 3, 1])
  }

  @Test func labelsARowWithItsAge() {
    let now = Date(timeIntervalSince1970: 10_000)
    #expect(SpaceCd.aged("api", now.addingTimeInterval(-7200), now: now) == "api  · 2 h ago")
    #expect(SpaceCd.aged("api", nil, now: now) == "api")
  }

  @Test func detailsShowTheTrackingPRLastCommitAndChanges() {
    let outputs = [
      "status": "## feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]\n M Sources/a.swift\n?? b.txt",
      "log": "abc1234 Fix the login (2 hours ago, Jo)",
    ]
    let details = SpaceCd.details(of: space, choice: 1, herdr: nil) { arguments, _ in outputs[arguments[0]] }
    let lines = details.components(separatedBy: "\n")
    #expect(lines.contains("Branch: feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]"))
    #expect(lines.contains("PR: #12 open: Fix the login"))
    #expect(lines.contains("    https://github.com/org/api/pull/12"))
    #expect(lines.contains("Last commit: abc1234 Fix the login (2 hours ago, Jo)"))
    #expect(lines.suffix(3) == ["Changes (2):", "   M Sources/a.swift", "  ?? b.txt"])
    let overview = SpaceCd.details(of: space, choice: 0, herdr: nil) { arguments, _ in outputs[arguments[0]] }
    #expect(overview.contains("  api-plt-1  ⎇ feat/PLT-1/fix-login [ahead 1] · #12 open · 2 changes"))
    #expect(overview.contains("Other PRs:\n  web #3 merged"))
  }

  @Test func showsTheCachedDetailsWhileTheFreshOnesAreComputedThenCachesThem() throws {
    let temp = try TemporaryDirectory()
    let path = temp.path + "/nailgun.sqlite"
    let before = Date(timeIntervalSinceNow: -600)
    SpaceCdCache(path: path).store(temp.path, text: "old", updated: before)
    let gate = DispatchSemaphore(value: 0)
    let details = SpaceCd.load(keys: [temp.path, temp.path + "/gone"], cache: SpaceCdCache(path: path)) {
      gate.wait()
    } compute: { _, index in
      "fresh \(index)"
    }
    let cached = details.entry(0)
    #expect(cached.text == "old" && cached.updating)
    #expect(abs((cached.updated ?? .distantPast).timeIntervalSince(before)) < 1)
    #expect(details.text(0).hasPrefix("⟳ Updating… (last updated 10 min ago)\nold"))
    #expect(details.text(1) == "⟳ Loading…")
    gate.signal()
    let deadline = Date(timeIntervalSinceNow: 5)
    while details.version < 2, Date() < deadline {
      usleep(10_000)
    }
    #expect(details.text(0).hasPrefix("Updated just now\nfresh 0"))
    #expect(SpaceCdCache(path: path).entry(temp.path)?.text == "fresh 0")
    #expect(SpaceCdCache(path: path).entry(temp.path + "/gone") == nil, "gone directories are not cached")
  }

  @Test func takesTheOnlyPROfARepoWhoseBranchSyncHasNotRead() {
    let repository = SpaceRepository(path: "api-plt-1", repository: "~/src/github.com/org/api")
    let pr = SpacePullRequest(url: "https://github.com/org/api/pull/12")
    #expect(SpaceCd.pullRequest(of: repository, branch: "x", in: [pr]) == pr)
    let other = SpacePullRequest(url: "https://github.com/org/api/pull/13", branch: "y")
    #expect(SpaceCd.pullRequest(of: repository, branch: "x", in: [other]) == nil)
  }
}

@Suite struct SpaceCdSearchTests {
  @Test func normalizesPastedPRAndJiraURLs() {
    #expect(SpaceCd.normalizeQuery("https://github.com/org/api/pull/12/files") == "org/api#12")
    #expect(SpaceCd.normalizeQuery(" https://acme.atlassian.net/browse/PLT-42?focusedCommentId=1 ") == "PLT-42")
    #expect(SpaceCd.normalizeQuery("https://acme.atlassian.net/jira/boards/1?selectedIssue=PLT-42") == "PLT-42")
    #expect(SpaceCd.normalizeQuery("PLT-42") == "PLT-42")
    #expect(SpaceCd.normalizeQuery("login") == "login")
  }

  @Test func pickerMatchesSpaceAndRepositoryRowsFromPastedPRAndJiraURLs() {
    var config = SpaceConfig()
    config.tasks = [SpaceTask(key: "PLT-10"), SpaceTask(key: "PLT-20")]
    config.repositories = [
      SpaceRepository(path: "api-plt-10", repository: "org/api", branch: "feat/PLT-10/fix"),
      SpaceRepository(path: "web-plt-20", repository: "org/web", branch: "feat/PLT-20/ui"),
    ]
    config.prs = [
      SpacePullRequest(url: "https://github.com/org/web/pull/99", branch: "feat/PLT-20/ui")
    ]
    let space = Space(path: "/spaces/20261216-PLT-10-fix", config: config)
    let other = Space(path: "/spaces/20261216-other")

    var spaceModel = PickerModel(
      items: ["20261216-PLT-10-fix", "20261216-other"],
      searchTerms: [SpaceCd.searchTerms(of: space), SpaceCd.searchTerms(of: other)],
      multiple: false, preselected: [])
    spaceModel.setQuery("https://github.com/org/web/pull/99/files")
    #expect(spaceModel.rows.map(\.index) == [0])
    spaceModel.setQuery("https://acme.atlassian.net/browse/PLT-20")
    #expect(spaceModel.rows.map(\.index) == [0])

    let choices = SpaceCd.choices(in: space)
    var repositoryModel = PickerModel(
      items: choices.map(\.label), searchTerms: SpaceCd.searchTerms(forChoicesIn: space),
      multiple: false, preselected: [])
    repositoryModel.setQuery("https://github.com/org/web/pull/99")
    #expect(repositoryModel.rows.map(\.index) == [2])
    repositoryModel.setQuery("https://acme.atlassian.net/browse/PLT-20")
    #expect(repositoryModel.rows.map(\.index) == [2])
  }

  @Test func aPastedReferenceAlsoFindsTheRepositoriesOfEverySpace() {
    var config = SpaceConfig()
    config.repositories = [SpaceRepository(path: "web-plt-20", repository: "org/web", branch: "feat/PLT-20/ui")]
    config.prs = [SpacePullRequest(url: "https://github.com/org/web/pull/99", branch: "feat/PLT-20/ui")]
    let other = Space(path: "/spaces/20261216-PLT-20-ui", config: config)
    let here = Space(
      path: "/spaces/20261217-PLT-30-api",
      config: SpaceConfig(repositories: [
        SpaceRepository(path: "api-plt-30", repository: "org/api", branch: "feat/PLT-30/api")
      ]))
    let elsewhere = SpaceCd.repositoryRows(of: [here, other], excluding: here.path)
    #expect(elsewhere.map(\.label) == ["PLT-20-ui › web-plt-20"])
    #expect(elsewhere.map(\.choice) == [1])

    let choices = SpaceCd.choices(in: here)
    var model = PickerModel(
      items: [choices[1].label] + elsewhere.map(\.label),
      searchTerms: [SpaceCd.searchTerms(forChoicesIn: here)[1]] + elsewhere.map(\.terms), searchOnlyFrom: 1,
      multiple: false, preselected: [])
    #expect(model.rows.map(\.index) == [0])
    model.setQuery("web")
    #expect(model.rows.map(\.index).isEmpty)
    model.setQuery("https://github.com/org/web/pull/99")
    #expect(model.rows.map(\.index) == [1])
    model.setQuery("PLT-20")
    #expect(model.rows.map(\.index) == [1])
  }

  @Test func searchOnlyRowsAreListedOnlyForAPastedReference() {
    #expect(SpaceCd.lists(0, searchOnlyFrom: 1, query: ""))
    #expect(!SpaceCd.lists(1, searchOnlyFrom: 1, query: "api"))
    #expect(SpaceCd.lists(1, searchOnlyFrom: 1, query: "https://github.com/org/api/pull/3"))
    #expect(SpaceCd.lists(1, searchOnlyFrom: 1, query: " PLT-7 "))
    #expect(SpaceCd.lists(5, searchOnlyFrom: nil, query: ""))
  }

  @Test func matchingChoiceFindsTheUniqueRepositoryForAPRURLOrTicket() {
    var config = SpaceConfig()
    config.tasks = [SpaceTask(key: "PLT-10"), SpaceTask(key: "PLT-20")]
    config.repositories = [
      SpaceRepository(path: "api-plt-10", repository: "org/api", branch: "feat/PLT-10/fix"),
      SpaceRepository(path: "web-plt-20", repository: "org/web", branch: "feat/PLT-20/ui"),
    ]
    config.prs = [
      SpacePullRequest(url: "https://github.com/org/web/pull/99", branch: "feat/PLT-20/ui")
    ]
    let space = Space(path: "/spaces/20261216-PLT-10-fix", config: config)
    #expect(SpaceCd.matchingChoice(for: "https://github.com/org/web/pull/99/files", in: space) == 2)
    #expect(SpaceCd.matchingChoice(for: "https://acme.atlassian.net/browse/PLT-20", in: space) == 2)
    #expect(SpaceCd.matchingChoice(for: "PLT-10", in: space) == 1)
    #expect(SpaceCd.matchingChoice(for: "https://github.com/org/missing/pull/1", in: space) == nil)
  }

  @Test func resolveFindsSpaceAndRepositoryByPRURLOrTicket() throws {
    let temp = try TemporaryDirectory()
    let spaceDir = temp.path + "/20261216-PLT-10-fix"
    try FileManager.default.createDirectory(atPath: spaceDir, withIntermediateDirectories: true)
    let yaml = """
      tasks:
        - PLT-10
        - PLT-20
      repositories:
        - path: api-plt-10
          repository: org/api
          branch: feat/PLT-10/fix
        - path: web-plt-20
          repository: org/web
          branch: feat/PLT-20/ui
      prs:
        - url: https://github.com/org/web/pull/99
          branch: feat/PLT-20/ui
      """
    try yaml.write(toFile: spaceDir + "/space.yaml", atomically: true, encoding: .utf8)
    let store = SpaceStore(root: temp.path)

    let byPR = try #require(SpaceCd.resolve("https://github.com/org/web/pull/99/files", in: store))
    #expect(byPR.space.directory == "20261216-PLT-10-fix")
    #expect(byPR.choice == 2)

    let byTicket = try #require(SpaceCd.resolve("https://acme.atlassian.net/browse/PLT-20", in: store))
    #expect(byTicket.space.directory == "20261216-PLT-10-fix")
    #expect(byTicket.choice == 2)
  }
}
