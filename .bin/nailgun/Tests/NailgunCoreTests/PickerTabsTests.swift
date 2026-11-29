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

  @Test func staysOnTheFirstTabWithoutTabs() {
    #expect(PickerTabs.index(0, movedBy: 1, count: 0) == 0)
  }
}
