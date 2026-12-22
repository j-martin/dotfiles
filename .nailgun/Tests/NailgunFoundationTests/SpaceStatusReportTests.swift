import Testing

@testable import NailgunFoundation

@Suite struct SpaceStatusReportTests {
  private func space(tasks: [Bool], prs: [String?]) -> Space {
    var config = SpaceConfig()
    config.tasks = tasks.enumerated().map { SpaceTask(key: "PLT-\($0.offset)", done: $0.element ? true : nil) }
    config.prs = prs.enumerated().map {
      SpacePullRequest(url: "https://github.com/o/r/pull/\($0.offset)", state: $0.element)
    }
    return Space(path: "/s/20270101-x", config: config)
  }

  @Test func countsTheTasksDoneAndThePRsByState() {
    let row = SpaceStatusReport.row(
      space(tasks: [true, false], prs: ["merged", "closed", "open", nil]), status: .active, closable: false)
    #expect([row.tasksDone, row.tasks, row.prsMerged, row.prsClosed, row.prsOpen] == [1, 2, 1, 1, 2])
  }

  @Test func suggestsRemovingAClosableSpace() {
    let row = SpaceStatusReport.row(space(tasks: [true], prs: ["merged"]), status: .done, closable: true)
    #expect(row.suggestion == "remove it: space rm 20270101-x")
  }

  @Test func suggestsMovingTheTicketsOnceThePRsAreMerged() {
    let row = SpaceStatusReport.row(space(tasks: [false], prs: ["merged"]), status: .prsClosed, closable: false)
    #expect(row.suggestion == "move its tickets to Done: space rm 20270101-x offers it")
  }

  @Test func suggestsMergingOnceTheTasksAreDone() {
    let row = SpaceStatusReport.row(space(tasks: [true], prs: ["open"]), status: .active, closable: false)
    #expect(row.suggestion == "merge its PRs: space merge 20270101-x")
  }

  @Test func suggestsNothingWhileWorkIsLeft() {
    #expect(
      SpaceStatusReport.row(space(tasks: [false], prs: ["open"]), status: .active, closable: false).suggestion == nil)
  }

  @Test func tableLinesUpItsColumns() {
    let rows = [
      SpaceStatusReport.row(space(tasks: [true], prs: ["merged"]), status: .done, closable: true),
      SpaceStatusReport.row(space(tasks: [], prs: []), status: .active, closable: false),
    ]
    #expect(
      SpaceStatusReport.table(rows) == [
        "SPACE       TASKS     PRS       STATUS  NEXT",
        "20270101-x  1/1 done  1 merged  done    remove it: space rm 20270101-x",
        "20270101-x  -         -",
      ])
  }

  @Test func labelLeavesTheEmptyCellsOut() {
    let row = SpaceStatusReport.row(space(tasks: [false], prs: ["open"]), status: .active, closable: false)
    #expect(SpaceStatusReport.label(row) == "20270101-x  ·  0/1 done  ·  1 open")
  }

  @Test func stRunsStatus() {
    #expect(SpaceCLI.commandTree.expand(["st"]) == ["status"])
  }
}

@Suite struct StatusLineTests {
  @Test func keepsTheFirstLineThatFits() {
    #expect(StatusLine.fitted("\nSyncing x\nmore", width: 80) == "Syncing x")
  }

  @Test func cutsALongLineToTheWidth() {
    #expect(StatusLine.fitted("abcdefghij", width: 6) == "abcd…")
  }
}
