import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct HerdrNotesTests {
  private let layout = HerdrWindow(spaces: [
    .init(
      id: "s1", name: "dotfiles",
      tabs: [
        .init(id: "tb1", name: "review", terminals: [.init(terminal: "t1", app: "claude"), .init(terminal: "t2")])
      ]),
    .init(id: "s2", name: "api", tabs: [.init(id: "tb2", name: "fix", terminals: [.init(terminal: "t3")])]),
  ])

  @Test func listsEachNoteWhereItIsInTheLayoutsOrder() {
    let entries = HerdrNotes.entries(
      labels: [
        "t3": ["jm.note.tab": "merge it"],
        "t1": [
          "jm.note.space": "release", "jm.note.pane": "check the logs", "jm.note.pane.at": "2026-12-13T10:00:00Z",
        ],
      ],
      parents: [:], layout: layout)
    #expect(entries.map(\.place) == ["dotfiles › review › claude", "dotfiles", "api › fix"])
    #expect(entries.map(\.scope) == ["pane", "space", "tab"])
    #expect(entries[0].at == ISO8601DateFormatter().date(from: "2026-12-13T10:00:00Z"))
  }

  @Test func aSubAgentsNoteIsPlacedByItsParent() {
    let entries = HerdrNotes.entries(
      labels: ["t9": ["jm.note.tab": "look"]], parents: ["t9": "t3"], layout: layout)
    #expect(entries.map(\.place) == ["api › fix"])
    #expect(entries[0].terminal == "t9")
  }

  @Test func blankNotesAreSkippedAndUnshownOnesNamedByTheirTerminal() {
    let entries = HerdrNotes.entries(
      labels: ["t1": ["jm.note.tab": " "], "x7": ["jm.note.pane": "lost"]], parents: [:], layout: layout)
    #expect(entries.map(\.place) == ["x7"])
  }

  @Test func aLineKeepsTheNoteOnOneLine() {
    let entry = HerdrNotes.Entry(scope: "tab", terminal: "t1", place: "dotfiles › review", note: "one\ntwo")
    #expect(HerdrNotes.line(entry) == "Tab  dotfiles › review:  one ⏎ two")
  }
}
