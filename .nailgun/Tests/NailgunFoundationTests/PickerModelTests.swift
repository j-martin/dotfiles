import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct PickerModelTests {
  let repositories = ["org/api", "org/infra", "org/web", "other/infra"]

  private func type(_ text: String, into model: inout PickerModel) {
    for character in text {
      _ = model.handle(.character(character))
    }
  }

  @Test func filtersAsYouType() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    type("infra", into: &model)
    #expect(model.rows.map(\.index) == [1, 3])
  }

  @Test func endsOnAKeyWithTheHighlightedAndMarkedRows() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [0])
    model.keys = ["f"]
    _ = model.handle(.down)
    #expect(model.handle(.control("f")) == .key("f", highlighted: 1, marked: [0]))
    #expect(model.handle(.control("e")) == .none)
  }

  @Test func endsOnAKeyWithoutARowOnlyWhenItAllowsIt() {
    var model = PickerModel(items: [], multiple: false, preselected: [])
    model.keys = ["o", "d"]
    model.keysWithoutRow = ["o"]
    #expect(model.handle(.control("d")) == .none)
    #expect(model.handle(.control("o")) == .key("o", highlighted: -1, marked: []))
  }

  @Test func aKeyOfTheTabWinsOverItsMove() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    model.keys = ["n"]
    #expect(model.handle(.control("n")) == .key("n", highlighted: 0, marked: []))
    #expect(model.handle(.control("j")) == .none)
  }

  @Test func ranksTheLastItemsAfterEveryOtherMatch() {
    var model = PickerModel(items: ["infra archived", "api", "infra"], multiple: false, preselected: [])
    model.last = 0..<1
    type("infra", into: &model)
    #expect(model.rows.map(\.index) == [2, 0])
  }

  @Test func highlightsTheItemAsked() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    model.highlight(2)
    #expect(model.handle(.enter) == .done([2]))
  }

  @Test func asksAYesOrNoQuestionAsAPick() throws {
    let prompter = ScriptedPrompter()
    prompter.picks = [[0], [1]]
    let confirming = PickerConfirming(prompter)
    #expect(try confirming.confirm("Archive it?", default: false))
    #expect(try !confirming.confirm("Archive it?", default: true))
    #expect(prompter.preselections == [[1], [0]])
  }

  @Test func picksTheHighlightedRow() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    _ = model.handle(.down)
    #expect(model.handle(.enter) == .done([1]))
  }

  @Test func startsOnThePreselectedRow() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [2])
    #expect(model.handle(.enter) == .done([2]))
  }

  @Test func listsPreselectedItemsFirstAndMarked() {
    let model = PickerModel(items: repositories, multiple: true, preselected: [2, 3])
    #expect(model.rows.map(\.index) == [2, 3, 0, 1])
    #expect(model.marked == [2, 3])
  }

  @Test func tabMarksAndMovesDown() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [])
    _ = model.handle(.tab)
    _ = model.handle(.tab)
    #expect(model.handle(.enter) == .done([0, 1]))
  }

  @Test func tabUnmarksAMarkedRow() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [0])
    _ = model.handle(.tab)
    #expect(model.marked.isEmpty)
  }

  @Test func shiftTabMarksEveryShownRow() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [2])
    type("infra", into: &model)
    _ = model.handle(.shiftTab)
    #expect(model.marked == [2, 1, 3])
  }

  @Test func shiftTabUnmarksEveryShownRowWhenAllAreMarked() {
    var model = PickerModel(items: repositories, multiple: true, preselected: Set(repositories.indices))
    _ = model.handle(.shiftTab)
    #expect(model.marked.isEmpty)
  }

  @Test func togglesAllTheShownRows() {
    #expect(PickerModel.toggledAll(shown: [1, 3], marked: [3, 0]) == [3, 0, 1])
    #expect(PickerModel.toggledAll(shown: [1, 3], marked: [3, 1, 0]) == [0])
  }

  @Test func invertsTheMarksOfTheShownRows() {
    #expect(PickerModel.inverted(shown: [1, 3], marked: [3, 0]) == [0, 1])
    var model = PickerModel(items: repositories, multiple: true, preselected: [2])
    type("infra", into: &model)
    _ = model.handle(.control("r"))
    #expect(model.marked == PickerModel.inverted(shown: model.rows.map(\.index), marked: [2]))
    #expect(model.marked != [2])
  }

  @Test func marksSurviveFiltering() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [])
    _ = model.handle(.tab)
    type("web", into: &model)
    _ = model.handle(.tab)
    #expect(model.handle(.enter) == .done([0, 2]))
  }

  @Test func enterWithoutMarksPicksTheHighlightedRow() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [])
    #expect(model.handle(.enter) == .done([0]))
  }

  @Test func controlAMarksEveryShownRow() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [])
    type("infra", into: &model)
    _ = model.handle(.control("a"))
    #expect(model.marked == [1, 3])
  }

  @Test func controlWDeletesAWord() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    type("org infra", into: &model)
    _ = model.handle(.control("w"))
    #expect(model.query == "org ")
  }

  @Test func escapeCancels() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    #expect(model.handle(.escape) == .cancelled)
  }

  @Test func controlNAndPMove() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    _ = model.handle(.control("n"))
    _ = model.handle(.control("n"))
    _ = model.handle(.control("p"))
    #expect(model.highlighted == 1)
  }

  @Test func findsWithATypo() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    type("infar", into: &model)
    #expect(model.rows.map(\.index) == [1, 3])
  }

  @Test func decodesKeys() {
    let bytes = Array("a\u{1B}[A\u{1B}[B\u{1B}[Z\t\r\u{7F}\u{0E}\u{1B}é".utf8)
    #expect(
      PickerModel.keys(bytes) == [
        .character("a"), .up, .down, .shiftTab, .tab, .enter, .backspace, .control("n"), .escape, .character("é"),
      ])
  }

  @Test func skipsUnknownSequences() {
    #expect(PickerModel.keys(Array("\u{1B}[1;5Cx".utf8)) == [.character("x")])
  }

  @Test func rendersMarksAndMatches() {
    var model = PickerModel(items: repositories, multiple: true, preselected: [1])
    type("inf", into: &model)
    let screen = TerminalPicker.render(model, title: "Repositories", top: 0, columns: 80)
    #expect(screen.contains("2/4  (1 marked)"))
    #expect(screen.contains("● "))
  }

  @Test func rendersWhatTheQueryCreatesNextToIt() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    type("zzzz/new.md", into: &model)
    let none = TerminalPicker.render(model, title: "Open", top: 0, columns: 120, newItem: "zzzz/new.md")
    #expect(none.contains("⏎ creates zzzz/new.md"))
    var matching = PickerModel(items: repositories, multiple: false, preselected: [])
    type("inf", into: &matching)
    let some = TerminalPicker.render(matching, title: "Open", top: 0, columns: 120, newItem: "inf")
    #expect(some.contains("⌃⏎ creates inf"))
    let footer = TerminalPicker.render(matching, title: "Open", top: 0, columns: 200, creates: true)
    #expect(footer.contains("⌃⏎ or ⌃O creates the query"))
  }

  @Test func readsControlEnterAsTerminalsTellItFromEnter() {
    #expect(PickerModel.keys(Array("\u{1B}[27;5;13~".utf8)) == [.controlEnter])
    #expect(PickerModel.keys(Array("\u{1B}[13;5u".utf8)) == [.controlEnter])
    #expect(PickerModel.keys([0x0D]) == [.enter])
  }

  @Test func rendersTheDetailsOfTheHighlightedItemUnderTheList() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    model.pageSize = 4
    let details = PickerDetails(texts: repositories.map { "Details of \($0)\nsecond line\nthird line" })
    let screen = TerminalPicker.render(
      model, title: "Repositories", top: 0, columns: 40, detail: { details.text($0) }, previewHeight: 3)
    let lines = screen.components(separatedBy: "\r\n")
    #expect(lines[7].contains("─"))
    #expect(lines[8] == "Details of \(repositories[model.highlighted!])")
    #expect(lines[9].hasPrefix("second line"))
    #expect(!screen.contains("third line"))
  }

  @Test func theArrowsSwitchTabsAndTabDoesOnlyWithoutMarking() {
    #expect(PickerModel.keys(Array("\u{1B}[C\u{1B}[D".utf8)) == [.right, .left])
    #expect(TerminalPicker.tabOffset(.right, tabs: 2, multiple: false) == 1)
    #expect(TerminalPicker.tabOffset(.left, tabs: 2, multiple: true) == -1)
    #expect(TerminalPicker.tabOffset(.tab, tabs: 2, multiple: false) == 1)
    #expect(TerminalPicker.tabOffset(.shiftTab, tabs: 2, multiple: false) == -1)
    #expect(TerminalPicker.tabOffset(.tab, tabs: 2, multiple: true) == nil)
    #expect(TerminalPicker.tabOffset(.right, tabs: 1, multiple: false) == nil)
  }

  @Test func theQueryTypedInATabFiltersTheNextOne() {
    var model = PickerModel(items: repositories, multiple: false, preselected: [])
    model.setQuery("web")
    #expect(model.rows.map(\.index) == [2])
    #expect(model.query == "web")
  }

  @Test func rendersTheTabsUnderTheTitle() {
    let model = PickerModel(items: repositories, multiple: false, preselected: [])
    let screen = TerminalPicker.render(model, title: "Space", top: 0, columns: 80, tabs: ["Spaces", "Agents"], tab: 1)
    let lines = screen.components(separatedBy: "\r\n")
    #expect(lines[1].contains("Spaces") && lines[1].contains("\u{1B}[7;1m Agents "))
    #expect(screen.contains("←/→ or ⇥ tabs"))
  }

  @Test func aPrompterWithoutTabsPicksAmongEveryTabsItems() throws {
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    let picked = try prompter.pickOne(
      "Space", tabs: [PickerTab(title: "Spaces", items: ["a", "b"]), PickerTab(title: "Agents", items: ["c"])])
    #expect(picked.tab == 1 && picked.item == 0)
  }
}

@Suite struct DeferredPickerModelTests {
  private let items = ["api", "infra", "web", "worker"]

  @Test func aDeferredModelKeepsItsRowsUntilTheRankingOfItsQueryIsApplied() {
    var model = PickerModel(items: items, multiple: false, preselected: [])
    model.deferred = true
    _ = model.handle(.character("w"))
    #expect(model.stale)
    #expect(model.rows.count == 4)
    let rows = model.ranking(for: "w")
    model.apply(rows, for: "w")
    #expect(!model.stale)
    #expect(model.rows.map(\.index) == [2, 3])
  }

  @Test func aRankingOfAnEarlierQueryIsNotShown() {
    var model = PickerModel(items: items, multiple: false, preselected: [])
    model.deferred = true
    _ = model.handle(.character("w"))
    let earlier = model.ranking(for: "w")
    _ = model.handle(.character("e"))
    model.apply(earlier, for: "w")
    #expect(model.stale)
    #expect(model.rows.count == 4)
  }

  @Test func enterPicksAmongTheRowsOfTheQueryTyped() {
    var model = PickerModel(items: items, multiple: false, preselected: [])
    model.deferred = true
    _ = model.handle(.character("i"))
    _ = model.handle(.character("n"))
    #expect(model.handle(.enter) == .done([1]))
  }
}
