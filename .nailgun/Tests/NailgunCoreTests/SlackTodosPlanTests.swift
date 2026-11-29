import Foundation
import Testing

@testable import NailgunCore

private let marker = "slack-todos"

private func reminder(_ id: String, _ key: String, completed: Bool) -> ReminderItem {
  return ReminderItem(id: id, name: id, body: "\(marker) <\(key)>\n\nnotes", completed: completed)
}

private func todo(_ key: String) -> SlackTodoReminder {
  return SlackTodoReminder(key: key, title: key, notes: "\(marker) <\(key)>")
}

@Suite struct SlackTodosPlanTests {
  @Test func createsAReminderPerNewTodo() {
    let plan = SlackTodosSync.plan(reminders: [], todos: [todo("a")], complete: true, marker: marker, list: "Work")
    #expect(plan.changes.create?.map(\.title) == ["a"])
    #expect(plan.changes.list == "Work")
    #expect(plan.summary == "1 to-dos, 1 created, 0 completed")
  }

  @Test func completesAndRetiresTheRemindersOfGoneTodosWhenEveryTodoWasRead() {
    let plan = SlackTodosSync.plan(
      reminders: [reminder("1", "gone", completed: false)], todos: [], complete: true, marker: marker, list: "")
    let update = plan.changes.update?.first
    #expect(update?.id == "1")
    #expect(update?.completed == true)
    #expect(update?.notes == "\(marker)-done <gone>\n\nnotes")
  }

  @Test func onlyRetiresTheCompletedRemindersOfGoneTodos() {
    let plan = SlackTodosSync.plan(
      reminders: [reminder("1", "gone", completed: true)], todos: [], complete: true, marker: marker, list: "")
    #expect(plan.changes.update?.first?.completed == nil)
    #expect(plan.summary.hasSuffix("0 completed"))
  }

  @Test func keepsTheRemindersOfGoneTodosWhenSomeTodosWereNotRead() {
    let plan = SlackTodosSync.plan(
      reminders: [reminder("1", "gone", completed: false)], todos: [], complete: false, marker: marker, list: "")
    #expect(plan.changes.update?.isEmpty == true)
  }

  @Test func returnsTheTodosWhoseRemindersAreAllCompletedToCompleteInSlack() {
    let plan = SlackTodosSync.plan(
      reminders: [reminder("1", "a", completed: true), reminder("2", "b", completed: false)],
      todos: [todo("a"), todo("b")], complete: true, marker: marker, list: "")
    #expect(plan.toSlack == ["a": ["1"]])
    #expect(plan.retired["1"] == "\(marker)-done <a>\n\nnotes")
    #expect(plan.changes.create?.isEmpty == true)
  }

  @Test func keyIgnoresOtherMarkersAndMalformedLines() {
    #expect(SlackTodosSync.key(ofBody: "\(marker) <C1-2.3>\nx", marker: marker) == "C1-2.3")
    #expect(SlackTodosSync.key(ofBody: "\(marker)-done <C1-2.3>", marker: marker) == nil)
    #expect(SlackTodosSync.key(ofBody: "\(marker) <C1-2.3", marker: marker) == nil)
  }

  @Test func reminderTitleIsCutAtOneHundredCharactersWithTheTextInItsNotes() {
    let text = String(repeating: "a", count: 120)
    let result = SlackTodosSync.reminder(for: SlackTodo(key: "C1-2.3", text: text))
    #expect(result.title == "💬 " + String(repeating: "a", count: 100) + "…")
    #expect(result.notes.contains("\n\n" + text + "\n"))
  }

  @Test func reminderNotesKeepAnUnparsableDueDate() {
    let todo = SlackTodo(
      key: "C1-2.3", text: "hi", author: "jm", location: "general", due: "Someday", url: "https://x.slack.com/a")
    let result = SlackTodosSync.reminder(for: todo)
    #expect(result.notes == "slack-todos <C1-2.3>\n\nhttps://x.slack.com/a\njm in general\nDue Someday\n\n#slack")
    #expect(result.due == nil)
  }
}
