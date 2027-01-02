import Testing

@testable import NailgunFoundation

@Suite struct SpaceGitLogTests {
  @Test func expandsAGitAliasKeepingWhatSurroundsIt() {
    let aliases = ["dl": "-c diff.external=difft log --ext-diff --pretty='format:%h %s' --date local"]
    #expect(
      SpaceGitLog.expandAlias(["-c", "color.ui=always", "dl", "-3"]) { aliases[$0] }
        == [
          "-c", "color.ui=always", "-c", "diff.external=difft", "log", "--ext-diff", "--pretty=format:%h %s",
          "--date", "local", "-3",
        ])
  }

  @Test func leavesAShellAliasOrNoneAlone() {
    #expect(SpaceGitLog.expandAlias(["x"]) { _ in "!echo hi" } == ["x"])
    #expect(SpaceGitLog.expandAlias(["log"]) { _ in nil } == ["log"])
  }

  @Test func anAliasOfItselfStops() {
    #expect(SpaceGitLog.expandAlias(["lg"]) { _ in "lg --oneline" } == ["lg", "--oneline"])
  }

  @Test func splitsALogIntoOptionsRevisionsAndPaths() throws {
    let parts = try #require(
      SpaceGitLog.parts(["-c", "a=b", "log", "--date", "local", "main", "--", "README.md"]) { $0 == "main" })
    #expect(parts.global == ["-c", "a=b"])
    #expect(parts.options == ["--date", "local"])
    #expect(parts.revisions == ["main"])
    #expect(parts.paths == ["README.md"])
    #expect(
      parts.listing == [
        "-c", "a=b", "log", "--date", "local", "main", "--no-patch", "--format=%H%x09%ct", "--", "README.md",
      ])
    #expect(parts.showing("abc") == ["-c", "a=b", "log", "--date", "local", "-1", "abc", "--", "README.md"])
  }

  @Test func onlyALogThatCanBeShownCommitByCommitIsInterleaved() {
    #expect(SpaceGitLog.parts(["status"]) { _ in false } == nil)
    let path = SpaceGitLog.parts(
      ["log", "--date", "local", "tofu/keys.tf"], isRev: { _ in false }, isPath: { $0 == "tofu/keys.tf" })
    #expect(path?.paths == ["tofu/keys.tf"])
    #expect(path?.options == ["--date", "local"])
    #expect(SpaceGitLog.parts(["log", "--graph"]) { _ in false } == nil)
    #expect(SpaceGitLog.parts(["log", "--reverse"]) { _ in false } == nil)
  }

  @Test func readsAListedCommit() {
    #expect(SpaceGitLog.Commit(line: "abc\t1700000000") == SpaceGitLog.Commit(line: "abc\t1700000000"))
    #expect(SpaceGitLog.Commit(line: "abc\t1700000000")?.time == 1_700_000_000)
    #expect(SpaceGitLog.Commit(line: "not a commit") == nil)
  }

  @Test func theNewestCommitComesNextTheFirstRepositoryOnATie() {
    let commit = { (time: Int) in SpaceGitLog.Commit(line: "h\t\(time)") }
    #expect(SpaceGitLog.next([commit(1), commit(3), nil, commit(2)]) == 1)
    #expect(SpaceGitLog.next([commit(2), commit(2)]) == 0)
    #expect(SpaceGitLog.next([nil, nil]) == nil)
  }
}
