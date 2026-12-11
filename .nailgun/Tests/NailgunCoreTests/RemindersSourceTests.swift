import Testing

@testable import NailgunCore

@Suite struct RemindersSourceTests {
  @Test func usesItsOwnListWhenSet() {
    #expect(RemindersSource.jira.list(in: ["jira": "Tickets", "github": "Reviews"], fallback: "Work") == "Tickets")
  }

  @Test func fallsBackToTheSharedList() {
    #expect(RemindersSource.slack.list(in: ["jira": "Tickets"], fallback: "Work") == "Work")
    #expect(RemindersSource.github.list(in: ["github": " "], fallback: "") == "")
  }

  @Test func namesTheDefaultList() {
    #expect(RemindersSource.named(RemindersSource.defaultKey, in: ["default": " Reminders "]) == "Reminders")
    #expect(RemindersSource.named(RemindersSource.defaultKey, in: ["jira": "Tickets"]) == "")
  }
}
