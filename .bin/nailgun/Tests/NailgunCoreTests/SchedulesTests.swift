import Testing

@testable import NailgunCore

@Suite struct SchedulesTests {
  @Test func syncArgumentsPassTheListWhenSet() {
    #expect(ScheduleOutput.syncArguments("jira", list: "Work") == ["sync", "jira", "-list", "Work"])
    #expect(ScheduleOutput.syncArguments("jira", list: "") == ["sync", "jira"])
  }

  @Test func trimsTrailingWhitespaceOnly() {
    #expect(ScheduleOutput.trimmed("  a b \n\n") == "  a b")
  }

  @Test func detectsSnippetFiles() {
    #expect(ScheduleOutput.hasSnippetFiles([".hidden.yaml", "notes.txt"]) == false)
    #expect(ScheduleOutput.hasSnippetFiles(["github.yaml"]))
  }
}
