import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceMergeTests {
  let squash = SpaceMerge.Methods(squashMergeAllowed: true, mergeCommitAllowed: true, rebaseMergeAllowed: true)

  @Test func aReadyPRIsMergedNowSquashedWhenAllowed() {
    #expect(SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "CLEAN"), methods: squash) == .merge("--squash"))
  }

  @Test func aBlockedPRMergesOnceItsChecksPass() {
    #expect(SpaceMerge.plan(.init(state: "OPEN", mergeStateStatus: "BLOCKED"), methods: squash) == .auto("--squash"))
  }

  @Test func theRepositoryMethodIsUsedWhenSquashIsNotAllowed() {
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
      directory: "20261201-plt-1-fix")
    #expect(
      wake?.reason
        == "its PRs are merged (api#7), PLT-1 is In Review: close it with nailgun-core space rm 20261201-plt-1-fix")
    #expect(wake?.links == [url])
  }

  @Test func noReminderOnceAlreadyMergedOrWithEveryTicketDone() {
    let merged = [SpacePullRequest(url: "a", state: "merged")]
    let open = [SpaceTask(key: "PLT-1", status: "In Review")]
    #expect(SpaceMerge.mergedReminder(before: merged, after: merged, tasks: open, directory: "a") == nil)
    #expect(
      SpaceMerge.mergedReminder(
        before: [SpacePullRequest(url: "a", state: "open")], after: merged,
        tasks: [SpaceTask(key: "PLT-1", status: "Done", done: true)], directory: "a") == nil)
  }

  @Test func prMergeAliasExpands() {
    #expect(SpaceCLI.commandTree.expand(["p", "m"]) == ["prs", "merge"])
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

  @Test func rmPickAsksAboutTheOpenPRsOfEachSpace() throws {
    func space(_ name: String, open: Bool) -> Space {
      var config = SpaceConfig()
      config.prs = [SpacePullRequest(url: "https://github.com/org/api/pull/1", state: open ? "open" : "merged")]
      return Space(path: "/s/" + name, config: config)
    }
    let spaces = [
      space("20270101-merged", open: false), space("20270101-merge", open: true),
      space("20270101-anyway", open: true), space("20270101-keep", open: true),
    ]
    let prompter = ScriptedPrompter()
    prompter.picks = [[0], [1], [2]]
    var merged: [String] = []
    var reported: [String] = []
    let removed = try SpaceMerge.askAboutOpen(
      spaces, prompter: prompter, merge: { merged.append($0.directory) }, report: { reported.append($0) })
    #expect(removed.map(\.directory) == ["20270101-merged", "20270101-anyway"])
    #expect(merged == ["20270101-merge"])
    #expect(reported == ["Kept 20270101-keep"])
    #expect(prompter.asked.count == 3)
  }
}
