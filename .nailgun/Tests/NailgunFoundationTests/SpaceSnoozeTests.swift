import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceSnoozeTests {
  let since = Date(timeIntervalSince1970: 1_800_000_000)
  let utc = TimeZone(identifier: "UTC")!

  private func snooze(until: String? = nil) -> SpaceSnooze {
    return SpaceSnooze(since: since, until: until, statuses: ["PLT-1": "In Progress"])
  }

  private func review(author: String, state: String = "APPROVED", after seconds: TimeInterval = 60)
    -> PullRequestReview
  {
    return PullRequestReview(
      pullRequest: "org/api#7", pullRequestAuthor: "me", author: author, state: state,
      submittedAt: since.addingTimeInterval(seconds))
  }

  @Test func readsBackWhatItWrites() throws {
    let text = SpaceYAML.replace(key: "snoozed", with: snooze(until: "2027-01-15").value, in: "name: x\n")
    #expect(try SpaceConfig.parse(text).snoozed == snooze(until: "2027-01-15"))
  }

  @Test func readsBackAWake() throws {
    let wake = SpaceWake(at: since, reason: "PLT-1 is In Review")
    #expect(try SpaceConfig.parse(SpaceYAML.replace(key: "woke", with: wake.value, in: "")).woke == wake)
  }

  @Test func readsBackAWakeWithItsLinks() throws {
    let wake = SpaceWake(at: since, reason: "merged", links: ["https://github.com/o/a/pull/1", "https://x/2"])
    #expect(try SpaceConfig.parse(SpaceYAML.replace(key: "woke", with: wake.value, in: "")).woke == wake)
  }

  @Test func keepsTheStatusOfItsTickets() {
    var space = Space(path: "/s/20270101-x")
    space.config.tasks = [SpaceTask(key: "PLT-1", status: "In Progress"), SpaceTask(key: "PLT-2")]
    #expect(SpaceSnooze.of(space, until: nil, now: since).statuses == ["PLT-1": "In Progress"])
  }

  @Test func sleepsWhileNothingHappened() {
    let tasks = [SpaceTask(key: "PLT-1", status: "In Progress")]
    #expect(snooze().wakeReason(tasks: tasks, reviews: [], now: since, timeZone: utc) == nil)
  }

  @Test func wakesOnATicketMovedToAnotherStatus() {
    let tasks = [SpaceTask(key: "PLT-1", status: "In Review")]
    #expect(snooze().wakeReason(tasks: tasks, reviews: [], timeZone: utc) == "PLT-1 is In Review")
  }

  @Test func sleepsOnATicketMovedToDone() {
    let tasks = [SpaceTask(key: "PLT-1", status: "Done", done: true)]
    #expect(snooze().wakeReason(tasks: tasks, reviews: [], now: since, timeZone: utc) == nil)
  }

  @Test func wakesOnAReviewBySomeoneElse() {
    #expect(
      snooze().wakeReason(tasks: [], reviews: [review(author: "ana")], now: since, timeZone: utc)
        == "org/api#7 approved by ana")
  }

  @Test func sleepsOnTheAuthorsOwnReview() {
    #expect(snooze().wakeReason(tasks: [], reviews: [review(author: "me")], now: since, timeZone: utc) == nil)
  }

  @Test func sleepsOnAReviewFromBeforeTheSnooze() {
    #expect(
      snooze().wakeReason(tasks: [], reviews: [review(author: "ana", after: -60)], now: since, timeZone: utc) == nil)
  }

  @Test func wakesOnItsDay() {
    let day = since.addingTimeInterval(86400 * 3)
    #expect(
      snooze(until: "2027-01-18").wakeReason(tasks: [], reviews: [], now: day, timeZone: utc)
        == "snoozed until 2027-01-18")
  }

  @Test func readsAnUntilDayOnly() {
    #expect(SpaceSnooze.day("2027-01-18") == "2027-01-18")
    #expect(SpaceSnooze.day("tomorrow") == nil)
  }

  @Test func isMarkedSnoozed() {
    var space = Space(path: "/s/20270101-x")
    space.config.tasks = [SpaceTask(key: "PLT-1", status: "In Progress")]
    space.config.snoozed = snooze()
    #expect(SpaceStatus.of(space, lastActivity: since, staleDays: 14, now: since) == .snoozed)
  }

  @Test func isMarkedDoneOnceDoneWhileSnoozed() {
    var space = Space(path: "/s/20270101-x")
    space.config.tasks = [SpaceTask(key: "PLT-1", status: "Done", done: true)]
    space.config.snoozed = snooze()
    #expect(SpaceStatus.of(space, lastActivity: since, staleDays: 14, now: since) == .done)
  }

  @Test func snoozesThenWakesASpaceByHand() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: since, repositories: [])
    try SpaceSnoozes.snooze(space, until: "2027-02-01", store: actions.store, now: since)
    #expect(actions.store.load(space.path).config.snoozed == SpaceSnooze(since: since, until: "2027-02-01"))
    try SpaceSnoozes.wake(space, store: actions.store)
    #expect(actions.store.load(space.path).config.snoozed == nil)
  }

  @Test func offersTheDatedSpacesNotSnoozedNewestFirst() {
    var snoozed = Space(path: "/s/20270103-snoozed")
    snoozed.config.snoozed = snooze()
    let offered = SpaceSnoozes.offered([
      Space(path: "/s/20270101-old"), snoozed, Space(path: "/s/catchall"), Space(path: "/s/20270102-new"),
    ])
    #expect(offered.map(\.directory) == ["20270102-new", "20270101-old"])
  }

  @Test func refusesAnUntilThatIsNotADay() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: since, repositories: [])
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceSnoozes.snooze(space, until: "friday", store: actions.store)
    }
  }

  @Test func listsTheWokenSpacesUntilAcknowledged() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", date: since, repositories: [])
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
    try SpaceYAML.replace(key: "woke", with: SpaceWake(at: since, reason: "PLT-1 is In Review").value, in: text)
      .write(toFile: space.configPath, atomically: true, encoding: .utf8)
    #expect(SpaceSnoozes.woken(in: actions.store).map(\.path) == [space.path])
    try SpaceSnoozes.acknowledge(space, store: actions.store)
    #expect(SpaceSnoozes.woken(in: actions.store).isEmpty)
  }
}
