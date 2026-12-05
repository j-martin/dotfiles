/// The tabs of a picker, switched with the arrow keys.
public enum PickerTabs {
  /// Returns the tab `offset` tabs away from `index` among `count` tabs, wrapping around at both ends.
  public static func index(_ index: Int, movedBy offset: Int, count: Int) -> Int {
    guard count > 0 else {
      return 0
    }
    return ((index + offset) % count + count) % count
  }

  /// Returns the indices of the `titles` matching `query`, best first, with the shared picker matcher; ties keep the
  /// tabs' order. Every tab for no query.
  public static func matching(_ titles: [String], query: String) -> [Int] {
    return FuzzyMatcher.rank(Array(titles.indices), query: FuzzyQuery(query), text: { titles[$0] }).map(\.item)
  }

  /// Letters ⌃ keeps for the picker's rows, ⌃N and ⌃P moving down and up, never jumping to a tab.
  public static let rowLetters: Set<Character> = ["n", "p"]

  /// Returns the tab ⌃`letter` jumps to: the next one after `index` whose title starts with `letter`, ignoring case,
  /// cycling through them, nil when none does or the letter is one of `rowLetters`.
  public static func jump(_ titles: [String], letter: Character, from index: Int) -> Int? {
    let letter = Character(letter.lowercased())
    guard !rowLetters.contains(letter), !titles.isEmpty else {
      return nil
    }
    return (1...titles.count).map { (index + $0) % titles.count }.first { titles[$0].lowercased().first == letter }
  }
}

/// The keyboard shortcuts shown in the overlay under a picker.
public enum PickerShortcuts {
  /// Shortcuts of the pickers with tabs.
  public static let tabs = ["←/→, ⌃←/⌃→ or ⌃ and a letter switch tabs", "⇥ finds a tab"]

  /// Returns the overlay's text: the shortcuts of the highlighted row on a first line, then the picker's on a second,
  /// each joined with ` · `, nil when there is none.
  public static func text(row: [String], picker: [String]) -> String? {
    let lines = [row, picker].filter { !$0.isEmpty }.map { $0.joined(separator: " · ") }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }
}
