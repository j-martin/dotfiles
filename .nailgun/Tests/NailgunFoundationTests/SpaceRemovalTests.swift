import Foundation
import Testing

@testable import NailgunFoundation

/// Terminals answered from memory, recording those ended, labeled and sent text, from any thread.
final class FakeTerminals: SpaceTerminals, @unchecked Sendable {
  private let lock = NSLock()
  var running: [SpaceTerminal] = []
  var ended: [String] = []
  var labels: [String: String] = [:]
  var sent: [String: [String]] = [:]
  var restarted: [String: String] = [:]
  var herdr: String?
  var herdrNames: [String: String] = [:]
  var closedHerdr: [String] = []

  func herdrSpace(of space: Space) -> String? {
    return herdr
  }

  func renameHerdrSpace(_ id: String, to name: String) throws {
    lock.withLock { herdrNames[id] = name }
  }

  func closeHerdrSpace(_ id: String) throws {
    lock.withLock { closedHerdr.append(id) }
  }

  func label(_ terminal: SpaceTerminal, space: Space) throws {
    lock.withLock { labels[terminal.address] = space.path }
  }

  func send(_ terminal: SpaceTerminal, _ text: String) throws {
    lock.withLock { sent[terminal.address, default: []].append(text) }
  }

  func restart(_ terminal: SpaceTerminal, with command: String) throws {
    lock.withLock { restarted[terminal.address] = command }
  }

  func terminals(of space: Space) throws -> [SpaceTerminal] {
    return running
  }

  func end(_ terminal: SpaceTerminal) throws {
    lock.withLock { ended.append(terminal.address) }
  }
}

@Suite struct SpaceRemovalTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(_ workspace: Workspace) throws -> Space {
    let created = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-1 fix", date: date,
      repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))], type: "feat")
    return try workspace.worktree(try workspace.repository("org/docs"), in: created)
  }

  @Test func archivesKeepingTheBranches() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let terminals = FakeTerminals()
    terminals.running = [SpaceTerminal(address: "t1", cwd: space.path, status: "done")]
    let prompter = ScriptedPrompter()
    prompter.confirms = [true]
    let archived = try SpaceRemoval(actions: workspace.actions(prompter), terminals: terminals).remove(space)
    #expect(archived == workspace.settings.root + "/.archive/" + space.directory)
    #expect(!FileManager.default.fileExists(atPath: space.path))
    #expect(terminals.ended == ["t1"])
    let api = workspace.temp.path + "/src/github.com/org/api"
    #expect(SpaceGit.hasBranch("feat/PLT-1/fix", in: api))
    #expect(try SpaceGit.git(["worktree", "list"], in: api).split(separator: "\n").count == 1)
    #expect(FileManager.default.fileExists(atPath: workspace.temp.path + "/src/github.com/org/docs"))
  }

  @Test func leavesTheTerminalRunningItThenOffersDone() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: space.path, status: "done"),
      SpaceTerminal(address: "me", cwd: space.path, status: ""),
    ]
    let prompter = ScriptedPrompter()
    prompter.confirms = [true]
    let archived = try SpaceRemoval(actions: workspace.actions(prompter), terminals: terminals, caller: "me")
      .remove(space)
    #expect(archived != nil)
    #expect(terminals.ended == ["t1"])
    #expect(prompter.asked.first?.contains("1 terminal(s)") == true)
  }

  private func trackedActions(_ workspace: Workspace, _ prompter: ScriptedPrompter) -> SpaceActions {
    let tracking = SpaceTransitions(trackers: FakeTracker().trackers, prompter: prompter, report: { _ in })
    return SpaceActions(settings: workspace.settings, prompter: prompter, report: { _ in }, tracking: tracking)
  }

  @Test func leavingEveryRemainingTicketAsksNoMore() throws {
    let workspace = try Workspace()
    let first = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let second = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-2 two", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    let removed = SpaceRemoval(actions: trackedActions(workspace, prompter), terminals: FakeTerminals(), caller: nil)
      .remove([first, second], force: false)
    #expect(removed.archived.count == 2)
    #expect(prompter.asked == ["Move https://x.atlassian.net/browse/PLT-1 to Done?"])
  }

  @Test func aTicketTheSyncSawDoneIsNotOffered() throws {
    let workspace = try Workspace()
    var space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    space.config.tasks = [SpaceTask(key: "PLT-1", status: "Done", done: true)]
    let prompter = ScriptedPrompter()
    try SpaceRemoval(actions: trackedActions(workspace, prompter), terminals: FakeTerminals(), caller: nil)
      .remove(space)
    #expect(prompter.asked.isEmpty)
  }

  @Test func aTicketAlreadyDoneInItsTrackerIsNotOffered() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix", status: "Closed", stage: .done)]
    let prompter = ScriptedPrompter()
    var reports: [String] = []
    var actions = workspace.actions(prompter)
    actions.report = { reports.append($0) }
    actions.tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    try SpaceRemoval(actions: actions, terminals: FakeTerminals(), caller: nil).remove(space)
    #expect(prompter.asked.isEmpty)
    #expect(reports.contains("https://x.atlassian.net/browse/PLT-1 “Fix” is already Closed"))
  }

  @Test func theDoneQuestionShowsTheTicketTitle() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix the login", stage: .inProgress)]
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    var actions = workspace.actions(prompter)
    actions.tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    try SpaceRemoval(actions: actions, terminals: FakeTerminals(), caller: nil).remove(space)
    #expect(prompter.asked == ["Move https://x.atlassian.net/browse/PLT-1 “Fix the login” to Done?"])
  }

  @Test func asksAboutEachOpenTicketUpFrontThenNothingMore() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let tracker = FakeTracker()
    tracker.tasks = [
      "PLT-1": TrackerTask(key: "PLT-1", title: "Fix the login", status: "In Progress", stage: .inProgress)
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    var actions = workspace.actions(prompter)
    actions.tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    let removal = SpaceRemoval(actions: actions, terminals: FakeTerminals(), caller: nil)
    #expect(try removal.askAboutOpenTickets(space))
    #expect(try removal.remove(space, tickets: TicketQuestions(leaveAll: true)) != nil)
    #expect(prompter.asked == ["https://x.atlassian.net/browse/PLT-1 “Fix the login” is In Progress"])
  }

  @Test func abortingOnAnOpenTicketKeepsTheSpace() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    let removal = SpaceRemoval(actions: trackedActions(workspace, prompter), terminals: FakeTerminals(), caller: nil)
    #expect(try !removal.askAboutOpenTickets(space))
    #expect(FileManager.default.fileExists(atPath: space.path))
  }

  @Test func keepingTheTicketsAsksNothing() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 one", date: date, repositories: [])
    let prompter = ScriptedPrompter()
    try SpaceRemoval(actions: trackedActions(workspace, prompter), terminals: FakeTerminals(), caller: nil)
      .remove(space, tickets: TicketQuestions(leaveAll: true))
    #expect(prompter.asked.isEmpty)
  }

  @Test func severalSpacesWithTicketsAreAskedAboutOnceFirst() {
    let spaces = [Space(path: "/s/20270101-PLT-1-a"), Space(path: "/s/20270101-PLT-2-b")]
    #expect(TicketQuestions.upFrontQuestion(spaces) == "Move the 2 ticket(s) of these spaces to Done? PLT-1, PLT-2")
    #expect(TicketQuestions.upFrontQuestion([spaces[0]]) == nil)
    #expect(TicketQuestions.upFrontQuestion([Space(path: "/s/20270101-a"), Space(path: "/s/20270101-b")]) == nil)
  }

  @Test func closesItsHerdrSpace() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let terminals = FakeTerminals()
    terminals.herdr = "s3"
    try SpaceRemoval(actions: workspace.actions(ScriptedPrompter()), terminals: terminals).remove(space)
    #expect(terminals.closedHerdr == ["s3"])
  }

  @Test func keepsTheSpaceWhenABusyAgentIsKept() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: space.path + "/api-plt-1", agent: "claude-code", status: "working")
    ]
    let prompter = ScriptedPrompter()
    prompter.confirms = [false]
    #expect(try SpaceRemoval(actions: workspace.actions(prompter), terminals: terminals).remove(space) == nil)
    #expect(terminals.ended.isEmpty)
    #expect(FileManager.default.fileExists(atPath: space.path + "/api-plt-1"))
    #expect(prompter.asked.first?.hasPrefix("1 agent(s) still busy") == true)
  }

  @Test func asksAboutADirtyWorktree() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    try "x".write(toFile: space.path + "/api-plt-1/new.txt", atomically: true, encoding: .utf8)
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    #expect(try SpaceRemoval(actions: workspace.actions(prompter), terminals: FakeTerminals()).remove(space) == nil)
    #expect(FileManager.default.fileExists(atPath: space.path + "/api-plt-1/new.txt"))
  }

  @Test func listsTheUncommittedFilesOfADirtyWorktree() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    try "x".write(toFile: space.path + "/api-plt-1/new.txt", atomically: true, encoding: .utf8)
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    _ = try SpaceRemoval(actions: workspace.actions(prompter), terminals: FakeTerminals()).remove(space)
    #expect(prompter.asked.first?.contains("?? new.txt") == true)
  }

  @Test func cutsALongListOfUncommittedFiles() {
    let lines = (1...25).map { "?? f\($0)" }.joined(separator: "\n")
    let shown = SpaceRemoval.uncommitted(lines)
    #expect(shown.split(separator: "\n").count == 21)
    #expect(shown.hasSuffix("… 5 more"))
  }

  @Test func forceEndsBusyAgentsAndRemovesDirtyWorktreesWithoutAsking() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    try "x".write(toFile: space.path + "/api-plt-1/new.txt", atomically: true, encoding: .utf8)
    let terminals = FakeTerminals()
    terminals.running = [
      SpaceTerminal(address: "t1", cwd: space.path + "/api-plt-1", agent: "claude-code", status: "working")
    ]
    let prompter = ScriptedPrompter()
    let archived = try SpaceRemoval(actions: workspace.actions(prompter), terminals: terminals).remove(
      space, force: true)
    #expect(archived != nil)
    #expect(terminals.ended == ["t1"])
    #expect(prompter.asked.isEmpty)
  }

  @Test func forceLeavesTheTicketsAlone() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix", stage: .inProgress)]
    tracker.offered = [TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done)]
    let prompter = ScriptedPrompter()
    var actions = workspace.actions(prompter)
    actions.tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    try SpaceRemoval(actions: actions, terminals: FakeTerminals()).remove(space, force: true)
    #expect(tracker.applied.isEmpty)
    #expect(prompter.asked.isEmpty)
  }

  @Test func removesSeveralSpaces() throws {
    let workspace = try Workspace()
    let first = try space(workspace)
    let second = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-2 other", date: date.addingTimeInterval(86400), repositories: [])
    let removed = SpaceRemoval(actions: workspace.actions(ScriptedPrompter()), terminals: FakeTerminals())
      .remove([first, second], force: true)
    #expect(removed.archived.count == 2)
    #expect(removed.failed.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: first.path))
    #expect(!FileManager.default.fileExists(atPath: second.path))
  }

  @Test func keepsRemovingAfterASpaceIsKept() throws {
    let workspace = try Workspace()
    let first = try space(workspace)
    try "x".write(toFile: first.path + "/api-plt-1/new.txt", atomically: true, encoding: .utf8)
    let second = try workspace.actions(ScriptedPrompter()).create(
      typed: "PLT-2 other", date: date.addingTimeInterval(86400), repositories: [])
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let removed = SpaceRemoval(actions: workspace.actions(prompter), terminals: FakeTerminals())
      .remove([first, second], force: false)
    #expect(removed.failed == [first.directory])
    #expect(removed.archived.count == 1)
    #expect(FileManager.default.fileExists(atPath: first.path))
  }

  @Test func offersTheDatedSpacesTheClosableOnesPicked() throws {
    let workspace = try Workspace()
    let active = try space(workspace)
    let empty = try workspace.actions(ScriptedPrompter()).create(
      typed: "nothing", date: date.addingTimeInterval(86400), repositories: [])
    let offered = SpaceRemoval.offered(
      [active, empty], settings: workspace.settings, now: Date().addingTimeInterval(86400 * 30))
    #expect(offered.spaces.map(\.directory) == [active.directory, empty.directory])
    #expect(offered.preselected == [1])
  }

  @Test func offersDoneSayingWhoElseHasTheTicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let anyway = ScriptedPrompter()
    anyway.picks = [[1]]
    _ = try workspace.actions(anyway).create(
      typed: "PLT-1 other", date: date.addingTimeInterval(86400), repositories: [])
    let tracker = FakeTracker()
    tracker.tasks = ["PLT-1": TrackerTask(key: "PLT-1", title: "Fix", stage: .inProgress)]
    tracker.offered = [TrackerTransition(id: "31", name: "Close", to: "Done", stage: .done)]
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    var actions = workspace.actions(prompter)
    actions.tracking = SpaceTransitions(trackers: tracker.trackers, prompter: prompter, report: { _ in })
    try SpaceRemoval(actions: actions, terminals: FakeTerminals()).remove(space)
    #expect(prompter.asked.first?.contains("also in") == true)
    #expect(tracker.applied.map(\.id) == ["31"])
  }

  @Test func restoresTheWorktrees() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let actions = workspace.actions(ScriptedPrompter())
    let removal = SpaceRemoval(actions: actions, terminals: FakeTerminals())
    let archived = try #require(try removal.remove(space))
    let restored = try removal.restore(actions.store.load(archived))
    #expect(restored.path == space.path)
    #expect(SpaceGit.branch(at: space.path + "/api-plt-1") == "feat/PLT-1/fix")
    #expect(SpaceGit.branch(at: space.path + "/docs") == space.directory + "/docs")
    #expect(restored.config.repositories.count == 2)
  }

  @Test func createOffersToRestoreAnArchivedSpaceOfTheTicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let actions = workspace.actions(ScriptedPrompter())
    try SpaceRemoval(actions: actions, terminals: FakeTerminals()).remove(space)
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let restored = try workspace.actions(prompter).create(typed: "PLT-1 again", date: date, repositories: [])
    #expect(restored.path == space.path)
    #expect(prompter.asked == ["PLT-1 already has a space"])
  }
}
