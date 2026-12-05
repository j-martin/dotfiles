import Foundation

/// The rows a multiselect picker returns.
public enum PickerMarks {
  /// Returns the ids of the marked rows in the order of `all`, else the highlighted one, else none.
  public static func picked(all: [Int], marked: Set<Int>, highlighted: Int?) -> [Int] {
    let picked = all.filter(marked.contains)
    if !picked.isEmpty {
      return picked
    }
    return highlighted.map { [$0] } ?? []
  }

  /// Returns `ids` with the `marked` ones first, keeping their order otherwise, as a multiselect lists them.
  public static func markedFirst(_ ids: [Int], marked: Set<Int>) -> [Int] {
    return ids.filter(marked.contains) + ids.filter { !marked.contains($0) }
  }
}
