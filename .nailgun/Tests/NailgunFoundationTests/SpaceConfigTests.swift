import Foundation
import Testing
import Yams

@testable import NailgunFoundation

@Suite struct SpaceConfigTests {
  @Test func readsAnUnquotedTildeRootAsHome() throws {
    #expect(try YAMLDecoder().decode(SpaceConfig.self, from: "root: ~\n").root == "~")
  }

  @Test func readsTheType() throws {
    #expect(try SpaceConfig.parse("type: review\n").type == .review)
  }

  @Test func readsAnUnknownTypeAsMissing() throws {
    #expect(try SpaceConfig.parse("type: other\nname: x\n") == SpaceConfig(name: "x"))
  }

  @Test func reviewTypeMakesAReviewSpaceWhateverItsDirectory() {
    #expect(Space(path: "/s/20261205-PLT-1-x", config: SpaceConfig(type: .review)).kind == .review)
  }

  @Test func workTypeMakesATaskSpaceOfADirectoryNamedLikeAReview() {
    #expect(Space(path: "/s/20261205-review-api-7-x", config: SpaceConfig(type: .work)).kind == .task)
  }

  @Test func readsTheSubtype() throws {
    let config = try SpaceConfig.parse("type: ephemeral\nsubtype: scratch\n")
    #expect(config.type == .ephemeral && config.subtype == .scratch)
  }

  @Test func ephemeralSubtypeMakesTheKind() {
    let space = Space(path: "/s/20261205-PLT-1-x", config: SpaceConfig(type: .ephemeral, subtype: .review))
    #expect(space.kind == .review)
    #expect(space.isEphemeral)
  }

  @Test func oldReviewTypeIsEphemeral() {
    #expect(Space(path: "/s/20261205-PLT-1-x", config: SpaceConfig(type: .review)).isEphemeral)
  }

  @Test func scratchDirectoryIsEphemeral() {
    #expect(Space(path: "/s/20261205-scratch-x").ephemeralType! == (.ephemeral, .scratch))
  }

  @Test func workSpaceIsNotEphemeral() {
    #expect(!Space(path: "/s/20261205-review-api-7-x", config: SpaceConfig(type: .work)).isEphemeral)
  }

  @Test func withoutTypeTheDirectoryTellsTheKind() {
    #expect(Space(path: "/s/20261205-review-api-7-x").kind == .review)
  }

  @Test func emptyDocumentIsEmpty() throws {
    #expect(try SpaceConfig.parse("---\n") == SpaceConfig())
  }

  @Test func readsTheReposKeyWrittenBefore() throws {
    let config = try SpaceConfig.parse("repos:\n  - path: api\n    repo: ~/src/api\n")
    #expect(config.repositories == [SpaceRepository(path: "api", repository: "~/src/api")])
  }

  @Test func readsBareTaskKeys() throws {
    #expect(try SpaceConfig.parse("tasks:\n  - PLT-1240\n").tasks == [SpaceTask(key: "PLT-1240")])
  }

  @Test func readsTaskObjects() throws {
    let config = try SpaceConfig.parse("tasks:\n  - tracker: jira\n    key: PLT-1\n    status: Done\n")
    #expect(config.tasks == [SpaceTask(tracker: "jira", key: "PLT-1", status: "Done")])
  }

  @Test func readsPullRequestTitlesAndBranches() throws {
    let config = try SpaceConfig.parse(
      "prs:\n  - url: https://github.com/o/r/pull/1\n    state: open\n    title: Fix it\n    branch: fix/it\n")
    let expected = SpacePullRequest(
      url: "https://github.com/o/r/pull/1", state: "open", title: "Fix it", branch: "fix/it")
    #expect(config.prs == [expected])
  }

  @Test func mergesFetchedPullRequestTitlesAndBranches() {
    let current = [SpacePullRequest(url: "u1", state: "open", title: "Old", branch: "b1")]
    let fetched = [
      PullRequestInfo(url: "u1", state: "merged", title: "", head: nil),
      PullRequestInfo(url: "u2", state: "open", title: "New", head: "b2"),
    ]
    #expect(
      SpaceNetworkSync.merge(prs: current, with: fetched) == [
        SpacePullRequest(url: "u1", state: "merged", title: "Old", branch: "b1"),
        SpacePullRequest(url: "u2", state: "open", title: "New", branch: "b2"),
      ])
  }

  @Test func tellsContextURLsFromPaths() throws {
    let config = try SpaceConfig.parse("contexts:\n  - ~/notes/x\n  - https://a.slack.com/archives/C1\n")
    #expect(config.contexts == [SpaceContext(path: "~/notes/x"), SpaceContext(url: "https://a.slack.com/archives/C1")])
  }

  @Test func readsContextNotes() throws {
    let config = try SpaceConfig.parse("contexts:\n  - url: https://g.ai/d/1\n    note: Kickoff\n")
    #expect(config.contexts == [SpaceContext(url: "https://g.ai/d/1", note: "Kickoff")])
  }

  @Test func readsNullKeysAsEmpty() throws {
    #expect(try SpaceConfig.parse("name: x\ntasks:\nrepositories:\n").repositories == [])
  }

  @Test func readsIgnoredContexts() throws {
    #expect(try SpaceConfig.parse("contexts_ignored: [a.com]\n").contextsIgnored == ["a.com"])
  }
}

@Suite struct SpaceYAMLTests {
  let text = """
    ---
    # My space
    name: thing # keep me
    tasks:
    - PLT-1
    # about repositories
    repositories: []
    contexts:
      - ~/notes # mine

    """

  @Test func replacesAKeyKeepingTheRest() {
    let edited = SpaceYAML.replace(key: "tasks", with: SpaceYAML.value(of: [SpaceTask(key: "PLT-2")]), in: text)
    #expect(edited == text.replacingOccurrences(of: "tasks:\n- PLT-1", with: "tasks:\n  - PLT-2"))
  }

  @Test func keepsTheCommentBeforeTheNextKey() {
    let edited = SpaceYAML.replace(key: "tasks", with: .list([]), in: text)
    #expect(edited.contains("tasks: []\n# about repositories\nrepositories: []"))
  }

  @Test func appendsAMissingKey() {
    let edited = SpaceYAML.replace(
      key: "prs", with: SpaceYAML.value(of: [SpacePullRequest(url: "u", state: "open")]), in: text)
    #expect(edited.hasSuffix("  - ~/notes # mine\nprs:\n  - url: u\n    state: open\n"))
  }

  @Test func writesObjectsLeavingNilKeysOut() {
    let repository = SpaceRepository(
      path: "infra-PLT-1", repository: "~/src/github.com/org/infra", branch: "feat/PLT-1/x")
    let edited = SpaceYAML.replace(
      key: "repositories", with: SpaceYAML.value(of: [repository]), in: "repositories: []\n")
    #expect(
      edited
        == "repositories:\n  - path: infra-PLT-1\n    repository: ~/src/github.com/org/infra\n    branch: feat/PLT-1/x\n"
    )
  }

  @Test func readsAWorktreeKind() throws {
    let config = try SpaceConfig.parse("repositories:\n  - path: api\n    repository: org/api\n    kind: worktree\n")
    #expect(config.repositories == [SpaceRepository(path: "api", repository: "org/api")])
  }

  @Test func rejectsASymlinkedRepository() {
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceConfig.parse("repositories:\n  - path: api\n    repository: org/api\n    kind: symlink\n")
    }
  }

  @Test func doesNotMatchALongerKey() {
    #expect(SpaceYAML.blockRange(of: "contexts", in: ["contexts_ignored: []"]) == nil)
  }

  @Test(arguments: ["123", "true", "", "a: b", "#x", "- y"])
  func quotesWhatYAMLWouldReadDifferently(text: String) {
    #expect(SpaceYAML.quote(text).hasPrefix("\""))
  }

  @Test func roundTrips() throws {
    let config = SpaceConfig(
      tasks: [SpaceTask(tracker: "jira", key: "PLT-1", title: "Fix: the thing", status: "To Do")],
      repositories: [SpaceRepository(path: "api-123", repository: "~/src/x/api", ticket: "123")],
      prs: [SpacePullRequest(url: "https://github.com/o/r/pull/1", state: "merged")])
    var edited = SpaceYAML.replace(key: "tasks", with: SpaceYAML.value(of: config.tasks), in: "")
    edited = SpaceYAML.replace(key: "repositories", with: SpaceYAML.value(of: config.repositories), in: edited)
    edited = SpaceYAML.replace(key: "prs", with: SpaceYAML.value(of: config.prs), in: edited)
    #expect(try SpaceConfig.parse(edited) == config)
  }
}

@Suite struct SpaceOriginTests {
  let url = "https://team.slack.com/archives/C1/p1700000000000100"

  @Test func readsTheOrigin() throws {
    #expect(try SpaceConfig.parse("origin: \(url)\n").origin == url)
  }

  @Test func withoutOriginItIsNil() throws {
    #expect(try SpaceConfig.parse("type: work\n").origin == nil)
  }

  @Test func recordingTheOriginWritesItAfterTheType() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.record(origin: url, in: try actions.create(typed: "PLT-1 fix login", repositories: []))
    #expect(space.config.origin == url)
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
    #expect(text.contains("type: work\norigin: \(url)\n"))
  }

  @Test func recordingTheOriginAddsItAsAContext() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.record(origin: url, in: try actions.create(typed: "PLT-1 fix login", repositories: []))
    #expect(space.config.contexts == [SpaceContext(url: url, note: SpaceActions.originNote)])
  }

  @Test func originMustBeAURL() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1 fix login", repositories: [])
    #expect(throws: SpaceStore.Failure.self) { try actions.record(origin: "a thread", in: space) }
  }
}
