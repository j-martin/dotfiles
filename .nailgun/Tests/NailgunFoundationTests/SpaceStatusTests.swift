import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceStatusTests {
  let now = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(
    _ directory: String = "20261201-PLT-1-thing", tasks: [SpaceTask] = [], prs: [SpacePullRequest] = []
  ) -> Space {
    var config = SpaceConfig()
    config.tasks = tasks
    config.prs = prs
    return Space(path: "/spaces/" + directory, config: config)
  }

  private func status(_ space: Space, idleDays: Double = 0) -> SpaceStatus {
    return SpaceStatus.of(
      space, lastActivity: now.addingTimeInterval(-idleDays * 86400), staleDays: 14, now: now)
  }

  @Test func isDoneWhenEveryTaskIsDoneAndEveryPRMergedOrClosed() {
    let done = space(
      tasks: [SpaceTask(key: "PLT-1", status: "Won't Do", done: true)],
      prs: [SpacePullRequest(url: "u1", state: "merged"), SpacePullRequest(url: "u2", state: "closed")])
    #expect(status(done) == .done)
  }

  @Test func takesADoneStatusForDoneBeforeASyncSetsIt() {
    #expect(status(space(tasks: [SpaceTask(key: "PLT-1", status: "Done")])) == .done)
  }

  @Test func marksThePRsClosedWhenATaskIsOpen() {
    let open = space(
      tasks: [SpaceTask(key: "PLT-1", status: "In Review")], prs: [SpacePullRequest(url: "u", state: "merged")])
    #expect(status(open) == .prsClosed)
  }

  @Test func isActiveWithAnOpenPR() {
    let open = space(
      tasks: [SpaceTask(key: "PLT-1", status: "Done")], prs: [SpacePullRequest(url: "u", state: "open")])
    #expect(status(open) == .active)
  }

  @Test func isStaleWhenUntouchedForStaleDays() {
    let open = space(prs: [SpacePullRequest(url: "u", state: "draft")])
    #expect(status(open, idleDays: 15) == .stale)
    #expect(status(open, idleDays: 13) == .active)
  }

  @Test func isNotDoneWithoutTasksOrPRs() {
    #expect(status(space()) == .active)
  }

  @Test func anEphemeralSpaceIsStaleAfterEphemeralDays() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("spaces-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let scratch = directory + "/20261201-scratch-x"
    let work = directory + "/20261201-PLT-1-x"
    for path in [scratch, work] {
      try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
      try "x".write(toFile: path + "/NOTES.md", atomically: true, encoding: .utf8)
    }
    let later = Date().addingTimeInterval(5 * 86400)
    let settings = SpacesSettings(root: directory, staleDays: 14, ephemeralDays: 3)
    let spaces = [Space(path: work), Space(path: scratch)]
    #expect(SpaceStatus.of(spaces[1], settings: settings, now: later) == .stale)
    #expect(SpaceStatus.of(spaces[0], settings: settings, now: later) == .active)
    #expect(SpaceStatus.closable(spaces, settings: settings, now: later).map(\.path) == [scratch])
  }

  @Test func closableListsTheEphemeralSpacesFirst() {
    let done = [SpaceTask(key: "PLT-1", status: "Done")]
    let work = space(tasks: done)
    var review = space("20261201-review-api-7-x", prs: [SpacePullRequest(url: "u", state: "merged")])
    review.config.type = .ephemeral
    let settings = SpacesSettings(root: "/nowhere")
    #expect(
      SpaceStatus.closable([work, review], settings: settings, now: now).map(\.directory) == [
        review.directory, work.directory,
      ])
  }

  @Test func isEmptyWithoutRepositoriesTasksPRsContextsOrFiles() {
    let empty = SpaceStatus.of(
      space(), lastActivity: now.addingTimeInterval(-7200), staleDays: 14, holdsFiles: false, now: now)
    #expect(empty == .empty)
    #expect(empty.isClosable)
  }

  @Test func isNotEmptyWhileNew() {
    let new = SpaceStatus.of(
      space(), lastActivity: now.addingTimeInterval(-60), staleDays: 14, holdsFiles: false, now: now)
    #expect(new == .active)
  }

  @Test func isNotEmptyWithARepo() {
    var held = space()
    held.config.repositories = [SpaceRepository(path: "api-feat-x", repository: "~/src/github.com/org/api")]
    let status = SpaceStatus.of(
      held, lastActivity: now.addingTimeInterval(-7200), staleDays: 14, holdsFiles: false, now: now)
    #expect(status == .active)
  }

  @Test func undatedSpacesAreNeverEmpty() {
    let status = SpaceStatus.of(space("catchall"), lastActivity: nil, staleDays: 14, holdsFiles: false, now: now)
    #expect(status == .active)
  }

  @Test func holdsFilesWithANoteOrANonBlankNotes() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("space-\(UUID().uuidString)").path
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: directory) }
    let held = Space(path: directory)
    try "".write(toFile: directory + "/space.yaml", atomically: true, encoding: .utf8)
    try "".write(toFile: directory + "/AGENTS.md", atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(atPath: directory + "/.idea", withIntermediateDirectories: true)
    try " \n".write(toFile: directory + "/NOTES.md", atomically: true, encoding: .utf8)
    #expect(!SpaceStatus.holdsFiles(held))
    try "# Findings".write(toFile: directory + "/NOTES.md", atomically: true, encoding: .utf8)
    #expect(SpaceStatus.holdsFiles(held))
    try "".write(toFile: directory + "/NOTES.md", atomically: true, encoding: .utf8)
    try "x".write(toFile: directory + "/meeting.md", atomically: true, encoding: .utf8)
    #expect(SpaceStatus.holdsFiles(held))
  }

  @Test func ignoresTheTicketsOfAReviewSpace() {
    let review = space(
      "20261201-review-api-7-fix", tasks: [SpaceTask(key: "PLT-1", status: "In Progress")],
      prs: [SpacePullRequest(url: "u", state: "merged")])
    #expect(status(review) == .done)
  }

  @Test func neverMarksAnUndatedSpace() {
    #expect(status(space("catchall"), idleDays: 100) == .active)
  }

  @Test func labelsWithTheMark() {
    #expect(SpaceStatus.label(of: space(), status: .done) == "20261201-PLT-1-thing  [done]")
    #expect(SpaceStatus.label(of: space(), status: .active) == "20261201-PLT-1-thing")
  }

  @Test func readsTheGitDirectoryOfAWorktree() throws {
    let temp = try TemporaryDirectory()
    let worktree = try temp.directory("worktree")
    try "gitdir: /repository/.git/worktrees/w\n".write(toFile: worktree + "/.git", atomically: true, encoding: .utf8)
    #expect(SpaceStatus.gitDirectory(of: worktree) == "/repository/.git/worktrees/w")
  }
}
