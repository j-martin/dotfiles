import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceStatusTests {
  let now = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(
    _ folder: String = "20261201-PLT-1-thing", tasks: [SpaceTask] = [], prs: [SpacePullRequest] = []
  ) -> Space {
    var config = SpaceConfig()
    config.tasks = tasks
    config.prs = prs
    return Space(path: "/spaces/" + folder, config: config)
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

  @Test func readsTheGitFolderOfAWorktree() throws {
    let temp = try TemporaryFolder()
    let worktree = try temp.folder("worktree")
    try "gitdir: /repo/.git/worktrees/w\n".write(toFile: worktree + "/.git", atomically: true, encoding: .utf8)
    #expect(SpaceStatus.gitDirectory(of: worktree) == "/repo/.git/worktrees/w")
  }
}
