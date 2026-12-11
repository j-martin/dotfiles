import Testing

@testable import NailgunCore

@Suite struct SchedulesTests {
  @Test func syncArgumentsPassTheListWhenSet() {
    #expect(ScheduleOutput.syncArguments("jira", list: "Work") == ["sync", "jira", "-clipboard", "-list", "Work"])
    #expect(ScheduleOutput.syncArguments("jira", list: "") == ["sync", "jira", "-clipboard"])
    #expect(ScheduleOutput.syncArguments("jira", list: "", dryRun: true) == ["sync", "jira", "-clipboard", "-dry-run"])
  }

  @Test func destinationNamesTheListAndTheDryRun() {
    #expect(ScheduleOutput.destination(list: "Work", dryRun: false) == " in Work")
    #expect(ScheduleOutput.destination(list: "Work", dryRun: true) == " in Work (dry run)")
    #expect(ScheduleOutput.destination(list: "", dryRun: false) == " in the default list")
  }

  @Test func splitsTheClipboardLinksFromTheLoggedOutput() {
    let output = [
      "2026/12/01 10:00:00 create: x",
      ScheduleOutput.clipboardLine(url: "https://github.com/o/r/pull/1", title: "Fix\tthe\nthing"),
      "2026/12/01 10:00:01 1 requested",
    ].joined(separator: "\n")
    let (links, rest) = ScheduleOutput.links(in: output)
    #expect(links == [ScheduleOutput.Link(url: "https://github.com/o/r/pull/1", title: "Fix the thing")])
    #expect(rest == "2026/12/01 10:00:00 create: x\n2026/12/01 10:00:01 1 requested")
  }

  @Test func trimsTrailingWhitespaceOnly() {
    #expect(ScheduleOutput.trimmed("  a b \n\n") == "  a b")
  }

  @Test func detectsSnippetFiles() {
    #expect(ScheduleOutput.hasSnippetFiles([".hidden.yaml", "notes.txt"]) == false)
    #expect(ScheduleOutput.hasSnippetFiles(["github.yaml"]))
  }
}
