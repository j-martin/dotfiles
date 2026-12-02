import Testing

@testable import NailgunCore

@Suite struct PickerTabsTests {
  @Test func movesToTheNextOrPreviousTab() {
    #expect(PickerTabs.index(1, movedBy: 1, count: 3) == 2)
    #expect(PickerTabs.index(1, movedBy: -1, count: 3) == 0)
  }

  @Test func wrapsAroundAtBothEnds() {
    #expect(PickerTabs.index(2, movedBy: 1, count: 3) == 0)
    #expect(PickerTabs.index(0, movedBy: -1, count: 3) == 2)
  }

  @Test func matchingRanksTheTabsLikeTheLauncher() {
    let titles = ["All", "Email - nestoca", "GitHub - Coworkers - nestoca", "GitHub", "Code"]
    #expect(PickerTabs.matching(titles, query: "github") == [3, 2])
    #expect(PickerTabs.matching(titles, query: "ghc") == [2])
    #expect(PickerTabs.matching(titles, query: "co") == [4, 2])
    #expect(PickerTabs.matching(titles, query: "") == [0, 1, 2, 3, 4])
  }

  @Test func staysOnTheFirstTabWithoutTabs() {
    #expect(PickerTabs.index(0, movedBy: 1, count: 0) == 0)
  }

  @Test func jumpsToTheNextTabStartingWithTheLetterCyclingThroughThem() {
    let titles = ["All", "GCP", "Code", "GitHub", "Jira"]
    #expect(PickerTabs.jump(titles, letter: "j", from: 0) == 4)
    #expect(PickerTabs.jump(titles, letter: "g", from: 0) == 1)
    #expect(PickerTabs.jump(titles, letter: "G", from: 1) == 3)
    #expect(PickerTabs.jump(titles, letter: "g", from: 3) == 1)
    #expect(PickerTabs.jump(titles, letter: "j", from: 4) == 4)
    #expect(PickerTabs.jump(titles, letter: "z", from: 0) == nil)
  }

  @Test func keepsNAndPForTheRows() {
    #expect(PickerTabs.jump(["All", "Pull Requests", "Nesto"], letter: "p", from: 0) == nil)
    #expect(PickerTabs.jump(["All", "Pull Requests", "Nesto"], letter: "n", from: 0) == nil)
  }
}

@Suite struct PickerShortcutsTests {
  @Test func listsTheRowsShortcutsThenThePickers() {
    #expect(PickerShortcuts.text(row: ["⌘M a", "⌘O b"], picker: ["⏎ c"]) == "⌘M a · ⌘O b\n⏎ c")
    #expect(PickerShortcuts.text(row: [], picker: ["⏎ c"]) == "⏎ c")
    #expect(PickerShortcuts.text(row: [], picker: []) == nil)
  }
}
