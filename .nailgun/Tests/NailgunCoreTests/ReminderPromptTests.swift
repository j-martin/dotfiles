import Foundation
import Testing

@testable import NailgunCore

private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: 6, minute: 0))!

@Suite struct ReminderPromptTests {
  @Test func previewShowsTheParsedTitleAndDueDate() {
    let rows = ReminderPrompt.preview(query: "call bob in 30m", contextTitle: nil, hasNotes: false, now: now)
    #expect(rows == [ReminderPrompt.Row(text: "call bob", subText: "⏰ Tue Oct 27 06:30", noNote: false)])
  }

  @Test func previewOffersARowWithoutNotesWhenThereWouldBeNotes() {
    let rows = ReminderPrompt.preview(query: "call bob", contextTitle: "Page", hasNotes: true, now: now)
    #expect(rows.map(\.subText) == ["No due date   🔗 Page", "No due date   🚫 No note"])
    #expect(rows.map(\.noNote) == [false, true])
  }

  @Test func previewNamesAnEmptyTitle() {
    let rows = ReminderPrompt.preview(query: "", contextTitle: nil, hasNotes: false, now: now)
    #expect(rows.first?.text == "New reminder")
  }

  @Test func notesHoldTheSelectionAndTheContext() {
    let context = ReminderPrompt.describe(title: "Page", url: "https://x", details: ["d"])
    #expect(context == "Page\nhttps://x\nd")
    #expect(
      ReminderPrompt.notes(raw: "a\nb", oneLine: "a b", title: "call", context: context)
        == "a\nb\n\nPage\nhttps://x\nd")
  }

  @Test func notesSkipTheSelectionWhenItIsTheTitle() {
    #expect(ReminderPrompt.notes(raw: "a\nb", oneLine: "a b", title: "a  b", context: nil) == nil)
  }

  @Test func initialQueryStartsEmptyWhenAskedElsePrefillsSelectionOrContext() {
    #expect(ReminderPrompt.initialQuery(oneLine: "sel", contextTitle: "Page", empty: true) == "")
    #expect(ReminderPrompt.initialQuery(oneLine: "sel", contextTitle: "Page", empty: false) == "sel")
    #expect(ReminderPrompt.initialQuery(oneLine: "", contextTitle: "Page", empty: false) == "Page")
    #expect(ReminderPrompt.initialQuery(oneLine: "", contextTitle: nil, empty: false) == "")
  }

  @Test func notesOfATypedReminderKeepTheTypedLinesThenTheContext() {
    let notes = ReminderPrompt.notes(
      text: "call bob\nabout the lease", title: "call bob", raw: "bob's number", oneLine: "bob's number",
      context: "Contacts\nhttps://example.com", noNote: false)
    #expect(notes == "about the lease\n\nbob's number\n\nContacts\nhttps://example.com")
  }

  @Test func notesWithoutNoteKeepOnlyTheTypedLines() {
    let notes = ReminderPrompt.notes(
      text: "call bob\nabout the lease", title: "call bob", raw: "x", oneLine: "x", context: "Contacts",
      noNote: true)
    #expect(notes == "about the lease")
    #expect(
      ReminderPrompt.notes(text: "call bob", title: "call bob", raw: "", oneLine: "", context: nil, noNote: true)
        == nil)
  }
}
