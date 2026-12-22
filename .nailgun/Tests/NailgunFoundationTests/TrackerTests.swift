import Foundation
import Testing

@testable import NailgunFoundation

/// A tracker answering from memory, recording what it was asked to do.
class FakeTracker: Tracker {
  let name = "jira"
  var tasks: [String: TrackerTask] = [:]
  var offered: [TrackerTransition] = []
  var refuseOnce: TrackerMissingFields?
  var refusedOnce: TrackerRefused?
  var editable: [TrackerField] = []
  var updated: [(key: String, values: [String: TrackerFieldValue])] = []
  var applied: [(key: String, id: String, values: [String: TrackerFieldValue])] = []
  var assigned: [String] = []
  var taskLinks: [String: [String]] = [:]

  func links(of key: String) throws -> [String] {
    return taskLinks[key] ?? []
  }

  func task(_ key: String) throws -> TrackerTask {
    guard let task = tasks[key] else {
      throw JiraError("no \(key)")
    }
    return task
  }

  func children(of key: String) throws -> [TrackerTask] {
    return []
  }

  func transitions(_ key: String) throws -> [TrackerTransition] {
    return offered
  }

  func transition(_ key: String, _ transition: TrackerTransition, values: [String: TrackerFieldValue]) throws {
    if let refusal = refuseOnce {
      refuseOnce = nil
      throw refusal
    }
    if let refused = refusedOnce {
      refusedOnce = nil
      throw refused
    }
    applied.append((key, transition.id, values))
  }

  func assignToMe(_ key: String) throws {
    assigned.append(key)
  }

  func editableFields(_ key: String, refresh: Bool) throws -> [TrackerField] {
    return editable
  }

  func update(_ key: String, values: [String: TrackerFieldValue]) throws {
    updated.append((key, values))
  }

  func url(of key: String) -> String {
    return "https://x.atlassian.net/browse/" + key
  }

  var trackers: Trackers {
    return Trackers(defaultName: "jira") { _ in self }
  }
}

@Suite struct SpaceTransitionsTests {
  let resolution = TrackerField(
    id: "resolution", name: "Resolution", options: [.init(id: "1", label: "Fixed"), .init(id: "2", label: "Won't do")])

  @Test func asksTheRequiredFieldsThenApplies() throws {
    let tracker = FakeTracker()
    tracker.offered = [
      TrackerTransition(id: "11", name: "Start", to: "In Progress", stage: .inProgress),
      TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done, requiredFields: [resolution]),
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[1], [0]]
    let done = try SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
      .transition("AB-1", tracker: nil, filter: nil)
    #expect(done?.id == "31")
    #expect(tracker.applied.first?.values == ["resolution": .option("1")])
  }

  @Test func theOnlyMatchOfTheFilterPicksItself() throws {
    let tracker = FakeTracker()
    tracker.offered = [
      TrackerTransition(id: "11", name: "Start", to: "In Progress", stage: .inProgress),
      TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done),
    ]
    let done = try SpaceTransitions(trackers: tracker.trackers, prompter: ScriptedPrompter(), report: { _ in })
      .transition("AB-1", tracker: nil, filter: "PROGRESS")
    #expect(done?.id == "11")
  }

  @Test func asksOnceMoreForTheFieldsTheTrackerStillWants() throws {
    let tracker = FakeTracker()
    tracker.offered = [TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done)]
    tracker.refuseOnce = TrackerMissingFields(fields: [(id: "customfield_1", message: "Root cause is required")])
    let prompter = ScriptedPrompter()
    prompter.texts = ["A typo"]
    try SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
      .transition("AB-1", tracker: nil, filter: nil)
    #expect(tracker.applied.first?.values == ["customfield_1": .text("A typo")])
  }

  @Test func setsTheFieldsARefusalNamesThenTriesAgain() throws {
    let tracker = FakeTracker()
    tracker.offered = [TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done)]
    tracker.refusedOnce = TrackerRefused(messages: ["Classification and Assignee are Required"])
    tracker.editable = [
      TrackerField(id: "assignee", name: "Assignee", isAssignee: true),
      TrackerField(
        id: "customfield_7", name: "Classification",
        options: [.init(id: "1", label: "Bug"), .init(id: "2", label: "N/A")]),
      TrackerField(id: "summary", name: "Summary"),
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    try SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
      .transition("AB-1", tracker: nil, filter: nil)
    #expect(tracker.assigned == ["AB-1"])
    #expect(tracker.updated.first?.values == ["customfield_7": .option("2")])
    #expect(tracker.applied.map(\.id) == ["31"])
  }

  @Test func rethrowsARefusalNamingNoField() {
    let tracker = FakeTracker()
    tracker.offered = [TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done)]
    tracker.refusedOnce = TrackerRefused(messages: ["Not allowed"])
    #expect(throws: TrackerRefused.self) {
      try SpaceTransitions(trackers: tracker.trackers, prompter: ScriptedPrompter(), report: { _ in })
        .transition("AB-1", tracker: nil, filter: nil)
    }
  }

  @Test func movesAToDoTaskToInProgressOnly() throws {
    let tracker = FakeTracker()
    tracker.tasks = [
      "AB-1": TrackerTask(key: "AB-1", title: "x", stage: .toDo),
      "AB-2": TrackerTask(key: "AB-2", title: "y", stage: .done),
    ]
    tracker.offered = [
      TrackerTransition(id: "5", name: "Review", to: "In Review", stage: .inProgress),
      TrackerTransition(id: "11", name: "Start", to: "In Progress", stage: .inProgress),
    ]
    let transitions = SpaceTransitions(trackers: tracker.trackers, prompter: ScriptedPrompter(), report: { _ in })
    #expect(try transitions.move("AB-1", tracker: nil, from: .toDo, to: .inProgress, preferred: "In Progress"))
    #expect(try !transitions.move("AB-2", tracker: nil, from: .toDo, to: .inProgress, preferred: "In Progress"))
    #expect(tracker.applied.map(\.id) == ["11"])
  }

  @Test func claimsAnUnassignedTaskAndAsksForSomeoneElses() throws {
    let tracker = FakeTracker()
    tracker.tasks = [
      "AB-1": TrackerTask(key: "AB-1", title: "x"), "AB-2": TrackerTask(key: "AB-2", title: "y", assignee: "Sam"),
    ]
    let prompter = ScriptedPrompter()
    prompter.confirms = [false]
    let transitions = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    try transitions.claim("AB-1", tracker: nil)
    try transitions.claim("AB-2", tracker: nil)
    #expect(tracker.assigned == ["AB-1"])
  }
}

@Suite struct JiraTrackerTests {
  @Test func readsTheMissingFieldsOfARefusal() {
    let message =
      #"POST /x: https://x answered 400: {"errorMessages":[],"errors":{"customfield_1":"Root cause is required"}}"#
    #expect(JiraTracker.missingFields(in: message)?.fields.map(\.id) == ["customfield_1"])
    #expect(JiraTracker.missingFields(in: "timeout") == nil)
  }

  @Test func readsTheMessagesOfARefusalWithoutFields() {
    let message =
      #"POST /x: https://x answered 400: {"errorMessages":["Classification and Assignee are Required"],"errors":{}}"#
    #expect(JiraTracker.missingFields(in: message) == nil)
    #expect(JiraTracker.refusal(in: message)?.messages == ["Classification and Assignee are Required"])
  }

  @Test func aRefusalNamesWholeFieldNamesOnly() {
    let refused = TrackerRefused(messages: ["Classification and Assignee are Required"])
    let fields = ["Class", "Classification", "assignee", "Sign"].map { TrackerField(id: $0, name: $0) }
    #expect(refused.named(among: fields).map(\.name) == ["Classification", "assignee"])
  }

  @Test func cachesTheEditableFieldsByProject() throws {
    let cache = NSTemporaryDirectory() + "jira-fields-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: cache) }
    var requests = 0
    let client = JiraClient(baseURL: "https://x", email: "e", token: "t") { _, _, _, _ in
      requests += 1
      return Data(
        #"{"fields":{"assignee":{"name":"Assignee"},"customfield_7":{"name":"Classification","allowedValues":[{"id":"2","value":"N/A"}]}}}"#
          .utf8)
    }
    let tracker = JiraTracker(client: client, fieldsCache: cache)
    let fields = try tracker.editableFields("PLT-1", refresh: false)
    #expect(fields.map(\.name) == ["Assignee", "Classification"])
    #expect(fields.first?.isAssignee == true)
    #expect(fields.last?.options == [.init(id: "2", label: "N/A")])
    #expect(try tracker.editableFields("PLT-2", refresh: false) == fields)
    #expect(requests == 1)
    _ = try tracker.editableFields("PLT-2", refresh: true)
    #expect(requests == 2)
  }

  @Test(arguments: [("new", TrackerTask.Stage.toDo), ("indeterminate", .inProgress), ("done", .done), ("", .unknown)])
  func mapsTheStatusCategory(_ category: String, _ stage: TrackerTask.Stage) {
    #expect(JiraTracker.stage(category) == stage)
  }
}

/// Pull requests answered from memory.
struct FakePullRequests: PullRequestSource {
  var byBranch: [String: [PullRequestInfo]] = [:]
  var byURL: [String: PullRequestInfo] = [:]
  var byMention: [String: [String]] = [:]
  var reviewsByURL: [String: [PullRequestReview]] = [:]

  func pullRequests(repository: String, branch: String) throws -> [PullRequestInfo] {
    return byBranch[repository + " " + branch] ?? []
  }

  func pullRequest(url: String) throws -> PullRequestInfo {
    guard let pr = byURL[url] else {
      throw GitHubAPI.Failure("no \(url)")
    }
    return pr
  }

  func pullRequests(mentioning text: String, owner: String) throws -> [String] {
    return byMention[text] ?? []
  }

  func reviews(url: String) throws -> [PullRequestReview] {
    return reviewsByURL[url] ?? []
  }
}

@Suite struct SpaceNetworkSyncTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func findsTheBranchPRsAndRefreshesTheTasks() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(
      typed: "PLT-1 fix login", date: date, repositories: [RepositoryRequest(repository: repository)], type: "feat")
    try Shell.run("git", ["-C", repository.path, "remote", "add", "origin", "git@github.com:org/api.git"])
    let url = "https://github.com/org/api/pull/7"
    let tracker = FakeTracker()
    tracker.tasks = [
      "PLT-1": TrackerTask(key: "PLT-1", title: "Fix login", status: "To Do", url: "u1"),
      "PLT-2": TrackerTask(key: "PLT-2", title: "Logout", status: "Done", url: "u2"),
    ]
    let source = FakePullRequests(byBranch: [
      "org/api feat/PLT-1/fix-login": [PullRequestInfo(url: url, state: "open", title: "PLT-2 Add the logout")]
    ])
    let synced = try SpaceNetworkSync(
      settings: workspace.settings, trackers: tracker.trackers, pullRequests: source, report: { _ in }
    ).sync(space, store: actions.store)
    #expect(synced.config.prs == [SpacePullRequest(url: url, state: "open", title: "PLT-2 Add the logout")])
    #expect(
      synced.config.tasks == [
        SpaceTask(tracker: "jira", key: "PLT-1", title: "Fix login", status: "To Do", url: "u1"),
        SpaceTask(tracker: "jira", key: "PLT-2", title: "Logout", status: "Done", url: "u2"),
      ])
    #expect(try String(contentsOfFile: space.path + "/AGENTS.md", encoding: .utf8).contains("PLT-2: Logout (Done)"))
  }

  @Test func keepsWhatItCannotFetch() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    try actions.addPullRequest("https://github.com/org/api/pull/7", state: "draft", to: space)
    let synced = try SpaceNetworkSync(
      settings: workspace.settings, trackers: FakeTracker().trackers, pullRequests: FakePullRequests(), report: { _ in }
    ).sync(space, store: actions.store)
    #expect(synced.config.prs == [SpacePullRequest(url: "https://github.com/org/api/pull/7", state: "draft")])
    #expect(synced.config.tasks == [SpaceTask(key: "PLT-1")])
  }

  @Test func remindsToCloseTheTicketOnceTheLastPRIsMerged() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    let url = "https://github.com/org/api/pull/7"
    try actions.addPullRequest(url, state: "open", to: space)
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix login", status: "In Review", url: "u1")]
    let source = FakePullRequests(byURL: [url: PullRequestInfo(url: url, state: "merged", title: "Fix")])
    try SpaceNetworkSync(
      settings: workspace.settings, trackers: tracker.trackers, pullRequests: source, report: { _ in }
    )
    .sync(actions.store.load(space.path), store: actions.store)
    let woke = actions.store.load(space.path).config.woke
    #expect(
      woke?.reason
        == "its PRs are merged (api#7), PLT-1 is In Review: close it with nailgun-core space rm \(space.directory)")
    #expect(woke?.links == [url])
  }

  /// Returns the space `PLT-1 fix login` with the open PR `url` by `me`, snoozed at `date`.
  private func snoozedSpace(_ workspace: Workspace, url: String) throws -> (Space, SpaceStore) {
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: date, repositories: [])
    try actions.addPullRequest(url, state: "open", to: space)
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
    try SpaceYAML.replace(key: "snoozed", with: SpaceSnooze(since: date).value, in: text).write(
      toFile: space.configPath, atomically: true, encoding: .utf8)
    return (actions.store.load(space.path), actions.store)
  }

  @Test func wakesASnoozedSpaceOnAReview() throws {
    let workspace = try Workspace()
    let url = "https://github.com/org/api/pull/7"
    let (space, store) = try snoozedSpace(workspace, url: url)
    let source = FakePullRequests(
      byURL: [url: PullRequestInfo(url: url, state: "open", title: "Fix", author: "me")],
      reviewsByURL: [
        url: [
          PullRequestReview(
            pullRequest: "org/api#7", pullRequestAuthor: nil, author: "ana", state: "APPROVED",
            submittedAt: date.addingTimeInterval(60))
        ]
      ])
    let synced = try SpaceNetworkSync(
      settings: workspace.settings, trackers: FakeTracker().trackers, pullRequests: source, report: { _ in }
    ).sync(space, store: store)
    #expect(synced.config.snoozed == nil)
    #expect(store.load(space.path).config.woke?.reason == "org/api#7 approved by ana")
  }

  @Test func keepsASpaceSnoozedWhileNothingHappened() throws {
    let workspace = try Workspace()
    let url = "https://github.com/org/api/pull/7"
    let (space, store) = try snoozedSpace(workspace, url: url)
    let source = FakePullRequests(byURL: [url: PullRequestInfo(url: url, state: "open", title: "Fix", author: "me")])
    _ = try SpaceNetworkSync(
      settings: workspace.settings, trackers: FakeTracker().trackers, pullRequests: source, report: { _ in }
    ).sync(space, store: store)
    #expect(store.load(space.path).config.snoozed == SpaceSnooze(since: date))
  }

  @Test func putsTheDirectoryTicketFirst() {
    let merged = SpaceNetworkSync.merge(
      tasks: [SpaceTask(key: "PLT-2"), SpaceTask(key: "PLT-1")], with: [], first: "PLT-1")
    #expect(merged.map(\.key) == ["PLT-1", "PLT-2"])
  }

  @Test func readsThePullRequestPath() {
    #expect(GitHubPullRequests.apiPath(of: "https://github.com/org/api/pull/12/files") == "repos/org/api/pulls/12")
  }

  @Test func readsTheState() {
    let merged = GitHubPullRequests.Pull(htmlURL: "u", title: nil, state: "closed", draft: false, mergedAt: "2026")
    let draft = GitHubPullRequests.Pull(htmlURL: "u", title: nil, state: "open", draft: true, mergedAt: nil)
    #expect(merged.info.state == "merged" && draft.info.state == "draft")
  }
}

@Suite struct TrackedActionsTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func actions(_ workspace: Workspace, _ tracker: FakeTracker, _ prompter: ScriptedPrompter) -> SpaceActions {
    let tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    return SpaceActions(settings: workspace.settings, prompter: prompter, report: { _ in }, tracking: tracking)
  }

  @Test func namesASpaceAfterTheEditedTicketTitle() throws {
    let workspace = try Workspace()
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix the login redirect")]
    let prompter = ScriptedPrompter()
    prompter.texts = ["Fix the login"]
    let space = try actions(workspace, tracker, prompter).create(typed: "PLT-1", date: date, repositories: [])
    #expect(SpaceName.undated(space.directory) == "PLT-1-fix-login")
  }

  @Test func startsTheTicketOfANewBranch() throws {
    let workspace = try Workspace()
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix", stage: .toDo)]
    tracker.offered = [TrackerTransition(id: "11", name: "Start", to: "In Progress", stage: .inProgress)]
    let space = try actions(workspace, tracker, ScriptedPrompter()).create(
      typed: "PLT-1 fix", date: date,
      repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))], type: "feat")
    #expect(space.config.repositories.map(\.branch) == ["feat/PLT-1/fix"])
    #expect(tracker.applied.map(\.id) == ["11"])
    #expect(tracker.assigned == ["PLT-1"])
  }

  @Test func branchesOnThePickedChildOfAnEpic() throws {
    let workspace = try Workspace()
    let tracker = EpicTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Login", stage: .inProgress, type: "Epic")]
    tracker.kids = [
      TrackerTask(key: "PLT-2", title: "Done one", stage: .done), TrackerTask(key: "PLT-3", title: "Add the logout"),
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let space = try actions(workspace, tracker, prompter).create(
      typed: "PLT-1 login", date: date,
      repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))], type: "feat")
    #expect(space.config.repositories.map(\.branch) == ["feat/PLT-3/add-the-logout"])
    #expect(space.config.tasks.map(\.key) == ["PLT-1", "PLT-3"])
  }

  @Test func picksTheEpicOrOneOfItsOpenIssues() throws {
    let workspace = try Workspace()
    let tracker = EpicTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Login", stage: .inProgress, type: "Epic")]
    tracker.kids = [
      TrackerTask(key: "PLT-2", title: "Done one", stage: .done), TrackerTask(key: "PLT-3", title: "Add the logout"),
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[1], [0]]
    let actions = actions(workspace, tracker, prompter)
    #expect(try actions.pickEpicOrChild("PLT-1") == "PLT-3")
    #expect(try actions.pickEpicOrChild("PLT-1") == "PLT-1")
  }

  @Test func keepsATicketThatIsNoEpic() throws {
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-4": TrackerTask(key: "PLT-4", title: "Fix", stage: .toDo)]
    #expect(try actions(try Workspace(), tracker, ScriptedPrompter()).pickEpicOrChild("PLT-4") == "PLT-4")
  }
}

/// A tracker whose epics have `kids`.
final class EpicTracker: FakeTracker {
  var kids: [TrackerTask] = []

  override func children(of key: String) throws -> [TrackerTask] {
    return kids
  }
}
