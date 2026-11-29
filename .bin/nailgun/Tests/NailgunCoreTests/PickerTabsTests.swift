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
}
