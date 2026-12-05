import Testing

@testable import NailgunCore

struct PickerMarksTests {
  @Test func picksTheMarkedRowsInTheirOrder() {
    #expect(PickerMarks.picked(all: [3, 1, 2], marked: [2, 3], highlighted: 1) == [3, 2])
  }

  @Test func picksTheHighlightedRowWhenNoneIsMarked() {
    #expect(PickerMarks.picked(all: [3, 1, 2], marked: [], highlighted: 1) == [1])
    #expect(PickerMarks.picked(all: [], marked: [], highlighted: nil).isEmpty)
  }

  @Test func listsTheMarkedRowsFirst() {
    #expect(PickerMarks.markedFirst([1, 2, 3, 4], marked: [3, 1]) == [1, 3, 2, 4])
  }
}
