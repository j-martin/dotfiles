import Testing

@testable import NailgunCore

@Suite struct SchedulesTests {
  @Test func syncArgumentsPassTheListWhenSet() {
    #expect(ScheduleOutput.syncArguments("jira", list: "Work") == ["sync", "jira", "-list", "Work"])
    #expect(ScheduleOutput.syncArguments("jira", list: "") == ["sync", "jira"])
  }

  @Test func readsTheIgnoredRepositoriesAfterTheMarker() {
    let output = "\u{1B}[0m noise\n__RIC_IGNORED_REPOSITORIES__ org/a,org/b \n"
    #expect(ScheduleOutput.ignoredRepositories(fromShellOutput: output) == "org/a,org/b")
  }

  @Test func ignoredRepositoriesAreEmptyWithoutTheMarker() {
    #expect(ScheduleOutput.ignoredRepositories(fromShellOutput: "noise") == "")
  }

  @Test func trimsTrailingWhitespaceOnly() {
    #expect(ScheduleOutput.trimmed("  a b \n\n") == "  a b")
  }

  @Test func detectsSnippetFiles() {
    #expect(ScheduleOutput.hasSnippetFiles([".hidden.yaml", "notes.txt"]) == false)
    #expect(ScheduleOutput.hasSnippetFiles(["github.yaml"]))
  }
}
