import Foundation
import Testing

@testable import NailgunCore

@Suite struct JiraTests {
  private let base = "https://x.atlassian.net"
  private let autoCompleted = JiraReminders.autoCompleted

  /// Returns an issue with the `Fix` summary.
  private func issue(_ key: String, _ status: String) -> JiraIssue {
    return JiraIssue(key: key, summary: "Fix", status: status)
  }

  /// Returns a reminder.
  private func reminder(_ id: String = "", _ name: String = "", _ body: String, completed: Bool = false)
    -> ReminderItem
  {
    return ReminderItem(id: id, name: name, body: body, completed: completed)
  }

  @Test(arguments: [
    ("jira-reminders <https://x.atlassian.net/browse/AB-1>\n\n#jira", "https://x.atlassian.net/browse/AB-1"),
    ("jira-reminders <https://x.atlassian.net/browse/AB2_C-12>", "https://x.atlassian.net/browse/AB2_C-12"),
    ("https://x.atlassian.net/browse/AB-1", nil),
    ("jira-reminders <https://x.atlassian.net/browse/ab-1>", nil),
    ("jira-reminders <https://x.atlassian.net/projects/AB>", nil),
    ("see jira-reminders <https://x.atlassian.net/browse/AB-1>", nil),
    ("", nil),
  ])
  func noteURLReadsTheIssueUrlAfterTheMarker(body: String, url: String?) {
    #expect(JiraReminders.noteURL(body) == url)
  }

  @Test func leavesOutTheIssuesInAnIgnoredStatus() {
    let issues = [issue("A-1", "Backlog"), issue("A-2", "In Progress"), issue("A-3", "blocked ")]
    #expect(JiraReminders.withoutIgnored(issues, statuses: ["backlog", "Blocked", ""]).map(\.key) == ["A-2"])
    #expect(JiraReminders.withoutIgnored(issues, statuses: []).count == 3)
  }

  @Test func planCreatesReopensCompletesAndRenames() {
    let issues = ["AB-1", "AB-2", "AB-3", "AB-6", "AB-7"].map { issue($0, "In Progress") }
    let reminders = [
      reminder(
        "open", "🎫 AB-2 [In Progress]: Fix #jira", "jira-reminders <https://x.atlassian.net/browse/AB-2>\n\n#jira"),
      reminder(
        "auto-done", "🎫 AB-3 [In Progress]: Fix #jira",
        "jira-reminders <https://x.atlassian.net/browse/AB-3>\n\n" + autoCompleted, completed: true),
      reminder("moved", "🎫 AB-6 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-6>"),
      reminder(
        "user-done", "🎫 AB-7 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-7>", completed: true),
      reminder("stale", "", "jira-reminders <https://x.atlassian.net/browse/AB-4>\n\n#jira"),
      reminder("stale-done", "", "jira-reminders <https://x.atlassian.net/browse/AB-5>", completed: true),
    ]

    let plan = JiraReminders.plan(baseURL: base + "/", issues: issues, reminders: reminders)

    #expect(
      plan.create == [
        .init(
          title: "🎫 AB-1 [In Progress]: Fix #jira", notes: "jira-reminders <https://x.atlassian.net/browse/AB-1>",
          url: "https://x.atlassian.net/browse/AB-1")
      ])
    #expect(
      plan.reopen == [ReminderUpdate(id: "auto-done", notes: "jira-reminders <https://x.atlassian.net/browse/AB-3>")])
    #expect(
      plan.complete == [
        ReminderUpdate(
          id: "stale", notes: "jira-reminders <https://x.atlassian.net/browse/AB-4>\n\n#jira\n\n" + autoCompleted)
      ])
    #expect(
      plan.rename == [
        .init(id: "moved", title: "🎫 AB-6 [In Progress]: Fix #jira", url: "https://x.atlassian.net/browse/AB-6")
      ])
  }

  @Test func planTransitionsRequestsDoneAndInProgress() {
    let issues = [
      issue("AB-1", "To Do"), issue("AB-2", "To Do"), issue("AB-3", "To Do"), issue("AB-4", "In Progress"),
      issue("AB-5", "To Do"), issue("AB-6", "To Do"),
    ]
    let reminders = [
      reminder("", "🎫 AB-1 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-1>", completed: true),
      reminder(
        "", "🎫 AB-2 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-2>\n\n" + autoCompleted,
        completed: true),
      reminder("", "🎫 AB-3 [To Do]: Fix p ", "jira-reminders <https://x.atlassian.net/browse/AB-3>"),
      reminder("", "🎫 AB-4 [In Progress]: Fix p", "jira-reminders <https://x.atlassian.net/browse/AB-4>"),
      reminder("", "🎫 AB-5 [To Do]: Fix map", "jira-reminders <https://x.atlassian.net/browse/AB-5>"),
      reminder("", "🎫 AB-9 [To Do]: Fix", "jira-reminders <https://x.atlassian.net/browse/AB-9>", completed: true),
    ]

    let requests = JiraReminders.planTransitions(baseURL: base, issues: issues, reminders: reminders)

    #expect(
      requests == [
        JiraTransitionRequest(key: "AB-1", target: JiraReminders.statusDone),
        JiraTransitionRequest(key: "AB-3", target: JiraReminders.statusInProgress),
      ])
  }

  @Test func withoutAutoCompletedRevertsWithAutoCompleted() {
    let body = "jira-reminders <https://x.atlassian.net/browse/AB-1>\n\n#jira"
    #expect(JiraReminders.withoutAutoCompleted(JiraReminders.withAutoCompleted(body)) == body)
  }

  @Test func pickTransitionPrefersTheNameThenTheDoneCategory() {
    let transitions = [
      JiraTransition(id: "1", to: "In progress", category: "indeterminate"),
      JiraTransition(id: "2", to: "Won't Do", category: "done"),
      JiraTransition(id: "3", to: "Done", category: "done"),
    ]
    #expect(JiraReminders.pickTransition(transitions, target: JiraReminders.statusInProgress)?.id == "1")
    #expect(JiraReminders.pickTransition(transitions, target: JiraReminders.statusDone)?.id == "3")
    #expect(JiraReminders.pickTransition(Array(transitions[..<2]), target: JiraReminders.statusDone)?.id == "2")
    #expect(JiraReminders.pickTransition(Array(transitions[1...]), target: JiraReminders.statusInProgress) == nil)
  }
}
