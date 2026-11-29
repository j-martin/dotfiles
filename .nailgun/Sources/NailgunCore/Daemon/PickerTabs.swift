/// The tabs of a picker, switched with the arrow keys.
public enum PickerTabs {
  /// Returns the tab `offset` tabs away from `index` among `count` tabs, wrapping around at both ends.
  public static func index(_ index: Int, movedBy offset: Int, count: Int) -> Int {
    guard count > 0 else {
      return 0
    }
    return ((index + offset) % count + count) % count
  }

  /// Returns the indices of the `titles` matching `query`, best first, like the launcher's ranking: the exact title, a
  /// prefix, a word prefix, a substring, then letters in order; ties keep the tabs' order. Every tab for no query.
  public static func matching(_ titles: [String], query: String) -> [Int] {
    let query = query.trimmingCharacters(in: .whitespaces).lowercased()
    let scored = titles.enumerated().compactMap { index, title -> (index: Int, match: Int)? in
      Launcher.match(title.lowercased(), query: query).map { (index, $0) }
    }
    return scored.sorted { $0.match != $1.match ? $0.match > $1.match : $0.index < $1.index }.map(\.index)
  }
}
