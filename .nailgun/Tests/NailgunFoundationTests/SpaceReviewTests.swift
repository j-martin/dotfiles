import Foundation
import Testing

@testable import NailgunFoundation

/// A clone of `org/api` whose origin is a bare repository holding the PR 7 at `refs/pull/7/head`.
private struct ReviewRepository {
  let workspace: Workspace
  let checkout: LocalRepository
  let remote: String
  let url = "https://github.com/org/api/pull/7"

  init() throws {
    workspace = try Workspace()
    checkout = try workspace.repository("org/api")
    remote = workspace.temp.path + "/remote.git"
    try Shell.run("git", ["clone", "--quiet", "--bare", checkout.path, remote])
    try Shell.run("git", ["-C", checkout.path, "remote", "add", "origin", remote])
    try push(commit: "PLT-5 first")
  }

  /// Adds a commit on the head of the PR `number`, from a scratch clone.
  func push(commit message: String, number: Int = 7) throws {
    let scratch = workspace.temp.path + "/scratch-" + UUID().uuidString
    try Shell.run("git", ["clone", "--quiet", remote, scratch])
    if (try? Shell.run("git", ["-C", scratch, "fetch", "--quiet", "origin", "refs/pull/\(number)/head"])) != nil {
      try Shell.run("git", ["-C", scratch, "checkout", "--quiet", "FETCH_HEAD"])
    }
    try Shell.run(
      "git",
      ["-C", scratch, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "--allow-empty", "-m", message])
    // The user's global hooks (`core.hooksPath`) must not run on the fixtures' pushes.
    try Shell.run(
      "git",
      ["-C", scratch, "-c", "core.hooksPath=/dev/null", "push", "--quiet", "origin", "HEAD:refs/pull/\(number)/head"])
  }

  func info(state: String = "open", body: String = "") -> PullRequestInfo {
    return PullRequestInfo(
      url: url, state: state, title: "Fix the login", number: 7, head: "feat/PLT-5/fix", base: "main", author: "dev",
      body: body, reviewers: ["me"])
  }
}

@Suite struct SpaceReviewTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func namesTheDirectoryAfterTheTicketAndTitle() throws {
    let reference = try #require(SpaceReview.reference("https://github.com/org/infra/pull/123/files"))
    let directory = SpaceReview.directory(reference, title: "PLT-9 Fix login redirect", head: nil, date: date)
    #expect(SpaceName.undated(directory) == "PLT-9-fix-login-redirect")
  }

  @Test func namesTheDirectoryWithoutTicketAfterTheRepositoryNumberAndTitle() throws {
    let reference = try #require(SpaceReview.reference("https://github.com/org/infra/pull/123"))
    let directory = SpaceReview.directory(reference, title: "Fix login redirect", head: "fix", date: date)
    #expect(SpaceName.undated(directory) == "infra-123-fix-login-redirect")
  }

  @Test func listsTheSpacesHoldingAPRFirst() {
    let url = "https://github.com/org/api/pull/7"
    var holding = SpaceConfig()
    holding.prs = [SpacePullRequest(url: "https://github.com/Org/api/pull/7/files", state: "open")]
    let spaces = [
      Space(path: "/s/20261209-b", config: SpaceConfig()), Space(path: "/s/20261208-a", config: holding),
      Space(path: "/s/20261207-c", config: SpaceConfig()),
    ]
    let ordered = SpaceReview.holdingFirst(spaces, url: url)
    #expect(ordered.map(\.space.directory) == ["20261208-a", "20261209-b", "20261207-c"])
    #expect(ordered.map(\.holds) == [true, false, false])
  }

  @Test func listsTheSpacesInTheirOrderForAnotherURL() {
    let spaces = [Space(path: "/s/20261209-b"), Space(path: "/s/20261208-a")]
    #expect(SpaceReview.holdingFirst(spaces, url: "https://x").map(\.space.directory) == ["20261209-b", "20261208-a"])
  }

  @Test func findsRelatedPullRequests() throws {
    let reference = try #require(SpaceReview.reference("https://github.com/org/api/pull/7"))
    let body = "Depends on #5. See https://github.com/org/web/pull/3 and https://github.com/org/api/pull/7"
    #expect(
      SpaceReview.relatedPullRequests(in: body, of: reference) == [
        "https://github.com/org/web/pull/3", "https://github.com/org/api/pull/5",
      ])
  }

  @Test func createsAWorktreeOnThePRHeadFilledFromThePR() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info(body: "Thread: https://t.slack.com/archives/C1/p2")])
    let actions = review.workspace.actions(ScriptedPrompter())
    let contexts = SpaceContextFinder(
      actions: actions, interactive: false, ignoredHostsPath: review.workspace.temp.path + "/hosts")
    let space = try #require(
      try SpaceReview(actions: actions, pullRequests: source, contexts: contexts).create(url: review.url, date: date))
    #expect(SpaceName.undated(space.directory) == "PLT-5-fix-login")
    #expect(space.displayName == "PLT-5-fix-login")
    #expect(space.kind == .review)
    #expect(SpaceGit.branch(at: space.path + "/api-7") == "feat/PLT-5/fix")
    #expect(space.config.tasks.map(\.key) == ["PLT-5"])
    #expect(space.config.prs == [SpacePullRequest(url: review.url, state: "open")])
    #expect(space.config.contexts.map(\.url) == ["https://t.slack.com/archives/C1/p2"])
    let notes = try String(contentsOfFile: space.path + "/NOTES.md", encoding: .utf8)
    #expect(notes.contains("Author: dev"))
    #expect(space.config.type == .ephemeral)
    #expect(space.config.subtype == .review)
  }

  @Test func syncRecordsTheTypeOfAReviewSpaceNamedSo() throws {
    let workspace = try Workspace()
    let path = try workspace.temp.directory("spaces/20261205-review-api-7-fix")
    try "prs: []\n".write(toFile: path + "/space.yaml", atomically: true, encoding: .utf8)
    let actions = workspace.actions(ScriptedPrompter())
    _ = try SpaceSync(settings: workspace.settings, report: { _ in }).syncLocal(
      actions.store.load(path), store: actions.store)
    #expect(actions.store.load(path).config.type == .ephemeral)
    #expect(actions.store.load(path).config.subtype == .review)
  }

  @Test func syncMigratesTheOldReviewType() throws {
    let workspace = try Workspace()
    let path = try workspace.temp.directory("spaces/20261205-a-review")
    try "type: review\nprs: []\n".write(toFile: path + "/space.yaml", atomically: true, encoding: .utf8)
    let actions = workspace.actions(ScriptedPrompter())
    _ = try SpaceSync(settings: workspace.settings, report: { _ in }).syncLocal(
      actions.store.load(path), store: actions.store)
    let text = try String(contentsOfFile: path + "/space.yaml", encoding: .utf8)
    #expect(text.hasPrefix("type: ephemeral\nsubtype: review\nprs: []\n"))
  }

  @Test func findsTheReviewSpaceByItsFirstPR() throws {
    let workspace = try Workspace()
    let path = try workspace.temp.directory("spaces/20261205-a-review")
    try "type: review\nprs:\n  - https://github.com/org/api/pull/7\n".write(
      toFile: path + "/space.yaml", atomically: true, encoding: .utf8)
    let reference = try #require(SpaceReview.reference("https://github.com/org/api/pull/7"))
    #expect(SpaceReview.existing(reference, in: workspace.actions(ScriptedPrompter()).store)?.path == path)
  }

  @Test func fillsTheWorkSpaceOfAPRAsAReviewSpace() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    otherInfo.head = "feat/PLT-5/other"
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [[0, 1]]
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).createSpace(
        url: review.url, date: date))
    #expect(space.config.type == .work)
    #expect(space.config.prs.map(\.url) == [review.url, other])
    #expect(space.config.repositories.map(\.path) == ["api-7", "api-8"])
    let notes = try String(contentsOfFile: space.path + "/NOTES.md", encoding: .utf8)
    #expect(notes.hasPrefix("# api#7: Fix the login"))
  }

  @Test func checksOutTheOtherPRsOfItsTicket() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    otherInfo.head = "feat/PLT-5/other"
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
        url: review.url, date: date))
    #expect(space.config.prs.map(\.url) == [review.url, other])
    #expect(space.config.repositories.map(\.path) == ["api-7", "api-8"])
    #expect(space.start == space.path + "/api-7")
    #expect(SpaceGit.branch(at: space.path + "/api-8") == "feat/PLT-5/other")
    #expect(prompter.asked == ["Other PRs of PLT-5 to check out"])
  }

  @Test(arguments: [[], [0]])
  func leavesOutTheOtherPRsOfItsTicketNotPicked(_ picks: [Int]) throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    otherInfo.head = "feat/PLT-5/other"
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [picks]
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
        url: review.url, date: date))
    #expect(space.config.repositories.map(\.path) == ["api-7"])
  }

  @Test func checksOutNoOtherPRUnattended() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source, interactive: false).create(
        url: review.url, date: date))
    #expect(space.config.repositories.map(\.path) == ["api-7"])
    #expect(prompter.asked.isEmpty)
  }

  @Test func picksTheOtherPRsBeforeFillingTheSpaceUnattended() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    otherInfo.head = "feat/PLT-5/other"
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let foreground = SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source)
    _ = try #require(try foreground.create(url: review.url, date: date, populate: false))
    let picked = try foreground.pickOtherPullRequests(url: review.url)
    #expect(picked == [other])
    #expect(SpaceReview.pickArguments(picked) == ["--pick-pr", other])
    let unattended = ScriptedPrompter()
    let space = try SpaceReview(
      actions: review.workspace.actions(unattended), pullRequests: source, interactive: false, picked: picked
    ).populate(url: review.url)
    #expect(space.config.repositories.map(\.path) == ["api-7", "api-8"])
    #expect(unattended.asked.isEmpty)
  }

  @Test func passesNoPickWhenNoneOfTheOtherPRsIsPicked() {
    #expect(SpaceReview.pickArguments([]) == ["--no-pick"])
  }

  @Test func listsAnotherPRWithItsStateAndTitle() {
    let url = "https://github.com/org/web/pull/3"
    let info = PullRequestInfo(url: url, state: "merged", title: "Add the form")
    #expect(SpaceReview.pickItem(url, info: info) == "org/web#3 (merged) Add the form")
    #expect(SpaceReview.pickItem(url, info: nil) == "org/web#3")
  }

  @Test func listsAnotherPRWithItsLastActivity() {
    let url = "https://github.com/org/web/pull/3"
    let info = PullRequestInfo(url: url, state: "open", title: "Add", updatedAt: date.addingTimeInterval(-7200))
    #expect(SpaceReview.pickItem(url, info: info, now: date) == "org/web#3 (open, updated 2 h ago) Add")
  }

  @Test func sortsTheOtherPRsByTheirLastActivity() {
    let info = { (url: String, seconds: TimeInterval?) in
      PullRequestInfo(url: url, state: "open", updatedAt: seconds.map { date.addingTimeInterval($0) })
    }
    let prs: [(url: String, info: PullRequestInfo?)] = [
      ("a", info("a", 10)), ("b", nil), ("c", info("c", 30)), ("d", info("d", nil)), ("e", info("e", 20)),
    ]
    #expect(SpaceReview.byActivity(prs).map(\.url) == ["c", "e", "a", "b", "d"])
  }

  @Test func preselectsNoneOfTheOtherPRs() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [[]]
    _ = try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
      url: review.url, date: date)
    #expect(prompter.preselections == [[]])
  }

  @Test func leavesOutTheExampleTicketsOfThePRTemplates() throws {
    let temp = try TemporaryDirectory()
    try temp.directory(".github/PULL_REQUEST_TEMPLATE")
    try "Ticket: PL-1234".write(
      toFile: temp.path + "/.github/pull_request_template.md", atomically: true, encoding: .utf8)
    try "Fixes OPS-1".write(
      toFile: temp.path + "/.github/PULL_REQUEST_TEMPLATE/bug.md", atomically: true, encoding: .utf8)
    #expect(SpaceReview.tickets(in: "PLT-7720 fix\nTicket: PL-1234\nFixes OPS-1", worktree: temp.path) == ["PLT-7720"])
  }

  @Test func groupsThePRsByRepositoryInTheirOrder() {
    let urls = [
      "https://github.com/org/api/pull/1", "https://github.com/org/web/pull/2", "https://github.com/Org/API/pull/3",
    ]
    #expect(SpaceReview.byRepository(urls) == [[urls[0], urls[2]], [urls[1]]])
  }

  @Test func detachesAnotherPRWhoseBranchIsCheckedOutElsewhereWithoutAsking() throws {
    let review = try ReviewRepository()
    try review.push(commit: "PLT-5 other", number: 8)
    try Shell.run("git", ["-C", review.checkout.path, "fetch", "--quiet", "origin", "refs/pull/8/head"])
    try Shell.run("git", ["-C", review.checkout.path, "checkout", "--quiet", "-b", "feat/PLT-5/other", "FETCH_HEAD"])
    let other = "https://github.com/org/api/pull/8"
    var otherInfo = review.info()
    otherInfo.url = other
    otherInfo.number = 8
    otherInfo.head = "feat/PLT-5/other"
    let source = FakePullRequests(
      byURL: [review.url: review.info(), other: otherInfo], byMention: ["PLT-5": [review.url, other]])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
        url: review.url, date: date))
    #expect(space.config.prs.map(\.url) == [review.url, other])
    #expect(SpaceGit.branch(at: space.path + "/api-8") == nil)
  }

  @Test func detachesWhenTheBranchClashesByCaseWithALocalOne() throws {
    let review = try ReviewRepository()
    try Shell.run("git", ["-C", review.checkout.path, "branch", "feat/plt-5/other"])
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(ScriptedPrompter()), pullRequests: source).create(
        url: review.url, date: date))
    #expect(SpaceGit.branch(at: space.path + "/api-7") == nil)
    #expect(!SpaceGit.hasBranch("feat/PLT-5/fix", in: review.checkout.path))
  }

  @Test func movesTheBranchHereWhenItIsCheckedOutElsewhere() throws {
    let review = try ReviewRepository()
    try Shell.run("git", ["-C", review.checkout.path, "fetch", "--quiet", "origin", "refs/pull/7/head"])
    try Shell.run("git", ["-C", review.checkout.path, "checkout", "--quiet", "-b", "feat/PLT-5/fix", "FETCH_HEAD"])
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
        url: review.url, date: date))
    #expect(SpaceGit.branch(at: space.path + "/api-7") == "feat/PLT-5/fix")
    #expect(SpaceGit.branch(at: review.checkout.path) == nil)
  }

  @Test func checksOutDetachedWhenPickedWhileTheBranchIsCheckedOutElsewhere() throws {
    let review = try ReviewRepository()
    try Shell.run("git", ["-C", review.checkout.path, "fetch", "--quiet", "origin", "refs/pull/7/head"])
    try Shell.run("git", ["-C", review.checkout.path, "checkout", "--quiet", "-b", "feat/PLT-5/fix", "FETCH_HEAD"])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let space = try #require(
      try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).create(
        url: review.url, date: date))
    #expect(SpaceGit.branch(at: space.path + "/api-7") == nil)
    #expect(SpaceGit.branch(at: review.checkout.path) == "feat/PLT-5/fix")
  }

  @Test func asksWhereTheBranchGoesInOneLine() {
    let reference = SpaceReview.Reference(owner: "org", repository: "api", number: 7)
    #expect(
      SpaceReview.branchQuestion(reference, head: "feat/PLT-5/fix", directory: "~/src/api")
        == "org/api#7: its branch feat/PLT-5/fix is checked out in ~/src/api")
  }

  @Test func fillsTheSpaceLaterWhenAskedTo() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info(body: "")])
    let actions = review.workspace.actions(ScriptedPrompter())
    let contexts = SpaceContextFinder(
      actions: actions, interactive: false, ignoredHostsPath: review.workspace.temp.path + "/hosts")
    let reviews = SpaceReview(actions: actions, pullRequests: source, contexts: contexts)
    let space = try #require(try reviews.create(url: review.url, date: date, populate: false))
    #expect(space.config.tasks.isEmpty)
    #expect(reviews.existing(url: review.url)?.path == space.path)
    #expect(try reviews.populate(url: review.url).config.tasks.map(\.key) == ["PLT-5"])
  }

  @Test func namesItsTerminalWithinWhatHcAllows() throws {
    let reference = SpaceReview.Reference(owner: "org", repository: String(repeating: "a", count: 40), number: 123)
    #expect(SpaceReview.terminalName(reference) == "review-" + String(repeating: "a", count: 21) + "-123")
  }

  @Test func returnsTheExistingReviewSpace() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let reviewer = SpaceReview(actions: review.workspace.actions(ScriptedPrompter()), pullRequests: source)
    let first = try #require(try reviewer.create(url: review.url, date: date))
    #expect(try reviewer.create(url: review.url, date: date)?.path == first.path)
  }

  @Test func createsATaskSpaceNamedAfterThePRWithItCheckedOut() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let actions = review.workspace.actions(ScriptedPrompter())
    let space = try #require(
      try SpaceReview(actions: actions, pullRequests: source).createSpace(url: review.url, date: date))
    #expect(space.directory == SpaceName.directory(name: "PLT-5-fix-login", date: date))
    #expect(space.config.tasks.map(\.key) == ["PLT-5"])
    #expect(space.config.prs == [SpacePullRequest(url: review.url, state: "open")])
    #expect(space.config.repositories.map(\.path) == ["api-7"])
  }

  @Test func opensTheSpaceAlreadyHoldingThePR() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let actions = review.workspace.actions(ScriptedPrompter())
    let first = try #require(
      try SpaceReview(actions: actions, pullRequests: source).createSpace(url: review.url, date: date))
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let second = try SpaceReview(actions: review.workspace.actions(prompter), pullRequests: source).createSpace(
      url: review.url, date: date)
    #expect(second?.path == first.path)
    #expect(second?.config.repositories.map(\.path) == ["api-7"])
  }

  @Test func checksAPROutAsAWorktreeOfASpace() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let actions = review.workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "my thing", date: date, repositories: [])
    let worktree = try SpaceReview(actions: actions, pullRequests: source).checkOut(url: review.url, into: space)
    #expect(worktree == space.path + "/api-7")
    #expect(SpaceGit.branch(at: space.path + "/api-7") == "feat/PLT-5/fix")
    let updated = actions.store.load(space.path)
    #expect(updated.config.prs == [SpacePullRequest(url: review.url, state: "open")])
    #expect(updated.config.repositories.map(\.path) == ["api-7"])
  }

  @Test func findsTheReviewSpaceOfAPRInAStore() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    let actions = review.workspace.actions(ScriptedPrompter())
    let first = try #require(
      try SpaceReview(actions: actions, pullRequests: source).create(url: review.url, date: date))
    let reference = try #require(SpaceReview.reference(review.url))
    #expect(SpaceReview.existing(reference, in: actions.store)?.path == first.path)
  }

  @Test func refreshMovesToTheNewHeadAndListsTheCommits() throws {
    let review = try ReviewRepository()
    let source = FakePullRequests(byURL: [review.url: review.info()])
    var actions = review.workspace.actions(ScriptedPrompter())
    var reports: [String] = []
    actions.report = { reports.append($0) }
    let reviewer = SpaceReview(actions: actions, pullRequests: source)
    let space = try #require(try reviewer.create(url: review.url, date: date))
    try review.push(commit: "Address the review")
    reviewer.refresh(space)
    #expect(reports.last?.contains("new head") == true)
    let notes = try String(contentsOfFile: space.path + "/NOTES.md", encoding: .utf8)
    #expect(notes.contains("Address the review"))
    let head = try SpaceGit.git(["log", "-1", "--format=%s"], in: space.path + "/api-7")
    #expect(head.contains("Address the review"))
  }

  @Test func refreshTellsWhenThePRIsMerged() throws {
    let review = try ReviewRepository()
    var reports: [String] = []
    var actions = review.workspace.actions(ScriptedPrompter())
    let space = try #require(
      try SpaceReview(actions: actions, pullRequests: FakePullRequests(byURL: [review.url: review.info()])).create(
        url: review.url, date: date))
    actions.report = { reports.append($0) }
    SpaceReview(actions: actions, pullRequests: FakePullRequests(byURL: [review.url: review.info(state: "merged")]))
      .refresh(space)
    #expect(reports.contains { $0.contains("merged") && $0.contains("msr") })
  }
}
