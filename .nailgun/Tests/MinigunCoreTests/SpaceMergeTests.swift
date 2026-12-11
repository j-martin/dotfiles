import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceMergeTests {
  let squash = SpaceMerge.Methods(squashMergeAllowed: true, mergeCommitAllowed: true, rebaseMergeAllowed: true)

  @Test func aReadyPRIsMergedNowSquashedWhenAllowed() {
    #expect(SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "CLEAN"), methods: squash) == .merge("--squash"))
  }

  @Test func aBlockedPRMergesOnceItsChecksPass() {
    #expect(SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "BLOCKED"), methods: squash) == .auto("--squash"))
  }

  @Test func theRepoMethodIsUsedWhenSquashIsNotAllowed() {
    let rebase = SpaceMerge.Methods(squashMergeAllowed: false, mergeCommitAllowed: false, rebaseMergeAllowed: true)
    #expect(SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "CLEAN"), methods: rebase) == .merge("--rebase"))
  }

  @Test func draftsConflictsAndMergedPRsAreSkipped() {
    #expect(
      SpaceMerge.plan(.init(state: "OPEN", isDraft: true, mergeStateStatus: "CLEAN"), methods: squash)
        == .skip("a draft"))
    #expect(
      SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "DIRTY"), methods: squash) == .skip("it has conflicts"))
    #expect(
      SpaceMerge.plan(.init(state: "MERGED", mergeStateStatus: "UNKNOWN"), methods: squash) == .skip("already merged"))
  }

  @Test func allMergedNeedsOneMergedAndNoneOpen() {
    #expect(
      SpaceMerge.allMerged([SpacePullRequest(url: "a", state: "merged"), SpacePullRequest(url: "b", state: "closed")]))
    #expect(
      !SpaceMerge.allMerged([SpacePullRequest(url: "a", state: "merged"), SpacePullRequest(url: "b", state: "draft")]))
    #expect(!SpaceMerge.allMerged([SpacePullRequest(url: "a", state: "closed")]))
    #expect(!SpaceMerge.allMerged([]))
  }

  @Test func theLastPRMergedWithATicketOpenReminds() {
    let url = "https://github.com/org/api/pull/7"
    let wake = SpaceMerge.mergedReminder(
      before: [SpacePullRequest(url: url, state: "open"), SpacePullRequest(url: "b", state: "merged")],
      after: [SpacePullRequest(url: url, state: "merged"), SpacePullRequest(url: "b", state: "merged")],
      tasks: [SpaceTask(key: "PLT-1", status: "In Review"), SpaceTask(key: "PLT-2", status: "Done", done: true)],
      folder: "20261201-plt-1-fix")
    #expect(
      wake?.reason
        == "its PRs are merged (api#7), PLT-1 is In Review: close it with minigun space rm 20261201-plt-1-fix")
    #expect(wake?.links == [url])
  }

  @Test func noReminderOnceAlreadyMergedOrWithEveryTicketDone() {
    let merged = [SpacePullRequest(url: "a", state: "merged")]
    let open = [SpaceTask(key: "PLT-1", status: "In Review")]
    #expect(SpaceMerge.mergedReminder(before: merged, after: merged, tasks: open, folder: "a") == nil)
    #expect(
      SpaceMerge.mergedReminder(
        before: [SpacePullRequest(url: "a", state: "open")], after: merged,
        tasks: [SpaceTask(key: "PLT-1", status: "Done", done: true)], folder: "a") == nil)
  }

  @Test func mrRunsMerge() {
    #expect(SpaceCLI.commandHelp.expand(["mr"]) == ["merge"])
  }
}

@Suite struct SpaceRemovalChecksTests {
  @Test func rmAsksAboutTheOpenPRsOnly() {
    var config = SpaceConfig()
    config.prs = [
      SpacePullRequest(url: "https://github.com/org/api/pull/7", state: "open"),
      SpacePullRequest(url: "https://github.com/org/web/pull/3", state: "draft"),
      SpacePullRequest(url: "https://github.com/org/api/pull/5", state: "merged"),
    ]
    #expect(
      SpaceMerge.openQuestion(Space(path: "/s/20270101-a", config: config))
        == "2 PR(s) of a still open: api#7, web#3 (draft)")
    #expect(SpaceMerge.openQuestion(Space(path: "/s/20270101-a")) == nil)
  }
}
