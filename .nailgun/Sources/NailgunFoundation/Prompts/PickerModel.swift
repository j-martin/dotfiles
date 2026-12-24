import Foundation

/// A key of the terminal picker.
public enum PickerKey: Equatable, Sendable {
  case character(Character)
  case up, down, left, right, pageUp, pageDown, home, end
  case enter, escape, tab, shiftTab, backspace
  /// ⌃⏎, which terminals that tell it from ⏎ send as `ESC [27;5;13~` (xterm's modifyOtherKeys, Herdr's) or
  /// `ESC [13;5u` (the kitty protocol).
  case controlEnter
  /// ⌃ and a letter, e.g. `control("n")`.
  case control(Character)
}

/// The state of a picker: the query, the matching rows, the highlighted one and the marked ones, shared by the
/// terminal picker and testable without a terminal.
public struct PickerModel: Sendable {
  public let items: [String]
  /// Optional extra searchable text per item, matched alongside `items[index]` without changing the displayed row.
  public let searchTerms: [String]?
  /// The first of the search-only items, listed only for a pasted PR URL or ticket (`SpaceCd.lists`); nil for none.
  public let searchOnlyFrom: Int?
  public let multiple: Bool
  /// The letters that end the pick with ⌃, see `Outcome.key`.
  public var keys: Set<Character> = []
  /// The `keys` that also act when no row is shown, the highlighted item then -1 (`PromptKey.withoutRow`).
  public var keysWithoutRow: Set<Character> = []
  /// The items ranked after every other match, see `PickerTab.last`.
  public var last: Range<Int>? {
    didSet { filter() }
  }
  public let tolerance: TypoTolerance
  public private(set) var query = ""
  /// The matching rows, best first.
  public private(set) var rows: [(index: Int, match: FuzzyMatch)] = []
  /// The highlighted row among `rows`.
  public private(set) var cursor = 0
  /// The marked items, by index in `items`, in the order they were marked.
  public private(set) var marked: [Int] = []
  /// The rows shown at once, for paging.
  public var pageSize = 10
  /// Whether a change of the query leaves `rows` as they are, `stale`, for the caller to rank them in the background
  /// (`ranking(for:)`, then `apply(_:for:)`), so typing in many items never waits.
  public var deferred = false
  /// Whether `rows` are those of an earlier query, see `deferred`.
  public private(set) var stale = false
  /// The texts searched: each item's, with its search terms.
  private let index: FuzzyIndex

  /// What a key did.
  public enum Outcome: Equatable {
    case none
    case done([Int])
    case cancelled
    /// ⌃ and one of `keys` pressed on the highlighted item, with the marked ones.
    case key(Character, highlighted: Int, marked: [Int])
  }

  /// Returns the model of `items`, the `preselected` ones marked and listed first.
  public init(
    items: [String], searchTerms: [String]? = nil, searchOnlyFrom: Int? = nil, multiple: Bool, preselected: Set<Int>,
    tolerance: TypoTolerance = .standard
  ) {
    self.items = items
    self.searchTerms = searchTerms
    self.searchOnlyFrom = searchOnlyFrom
    self.multiple = multiple
    self.tolerance = tolerance
    index = FuzzyIndex(
      items.indices.map { index in
        if let extra = searchTerms, extra.indices.contains(index), !extra[index].isEmpty {
          return items[index] + " " + extra[index]
        }
        return items[index]
      })
    marked = multiple ? preselected.sorted() : []
    filter()
    if !multiple, let first = preselected.min(), let row = rows.firstIndex(where: { $0.index == first }) {
      cursor = row
    }
  }

  /// Replaces the query, e.g. the one typed in another tab, filtering the rows again.
  public mutating func setQuery(_ query: String) {
    guard query != self.query else {
      return
    }
    self.query = query
    changed()
  }

  /// The highlighted item, by index in `items`.
  public var highlighted: Int? {
    return rows.indices.contains(cursor) ? rows[cursor].index : nil
  }

  /// Returns the rows of `query`, best first: what the rows become once it is the query. Pure, so it may run in the
  /// background while the query is typed, see `deferred`.
  public func ranking(for query: String) -> [(index: Int, match: FuzzyMatch)] {
    let preselectedFirst = Set(marked)
    let effective = SpaceCd.normalizeQuery(query)
    let candidates = Array(items.indices).filter {
      SpaceCd.lists($0, searchOnlyFrom: searchOnlyFrom, query: query)
    }
    let ranked = FuzzyMatcher.rank(
      index, candidates: candidates, query: FuzzyQuery(effective, typos: tolerance),
      tiebreak: effective.isEmpty ? { preselectedFirst.contains($0) && !preselectedFirst.contains($1) } : nil
    ).map { (index: $0.item, match: $0.match) }
    guard let last else {
      return ranked
    }
    return ranked.filter { !last.contains($0.index) } + ranked.filter { last.contains($0.index) }
  }

  /// Highlights `item` when it is shown, e.g. the one above an item just removed.
  public mutating func highlight(_ item: Int) {
    if let row = rows.firstIndex(where: { $0.index == item }) {
      cursor = row
    }
  }

  /// Shows `rows`, ranked for `query` (`ranking(for:)`), unless the query changed since.
  public mutating func apply(_ rows: [(index: Int, match: FuzzyMatch)], for query: String) {
    guard query == self.query else {
      return
    }
    self.rows = rows
    cursor = 0
    stale = false
  }

  /// Ranks the rows of the query now when they are stale, e.g. before picking one.
  public mutating func refresh() {
    if stale {
      filter()
    }
  }

  /// Ranks the rows of the new query, now or, `deferred`, by the caller.
  private mutating func changed() {
    if deferred {
      stale = true
    } else {
      filter()
    }
  }

  private mutating func filter() {
    rows = ranking(for: query)
    cursor = 0
    stale = false
  }

  /// Applies `key`; a letter of `keys` wins over what ⌃ and it does otherwise, e.g. ⌃N moving down.
  public mutating func handle(_ key: PickerKey) -> Outcome {
    if case .control(let letter) = key, keys.contains(letter) {
      if let highlighted {
        return .key(letter, highlighted: highlighted, marked: marked)
      }
      return keysWithoutRow.contains(letter) ? .key(letter, highlighted: -1, marked: marked) : .none
    }
    switch key {
    case .character(let character):
      query.append(character)
      changed()
    case .backspace, .control("h"):
      if !query.isEmpty {
        query.removeLast()
        changed()
      }
    case .control("u"):
      query = ""
      changed()
    case .control("w"):
      while query.last == " " {
        query.removeLast()
      }
      while let last = query.last, last != " " {
        query.removeLast()
      }
      changed()
    case .up, .control("p"), .control("k"): move(by: -1)
    case .down, .control("n"), .control("j"): move(by: 1)
    case .pageUp: move(by: -pageSize)
    case .pageDown: move(by: pageSize)
    case .home: cursor = 0
    case .end: cursor = max(rows.count - 1, 0)
    case .tab where multiple:
      toggleHighlighted()
      move(by: 1)
    case .shiftTab where multiple, .control("a") where multiple:
      marked = Self.toggledAll(shown: rows.map(\.index), marked: marked)
    case .control("r") where multiple && !keys.contains("r"):
      marked = Self.inverted(shown: rows.map(\.index), marked: marked)
    case .enter:
      refresh()
      if multiple && !marked.isEmpty {
        return .done(marked)
      }
      return highlighted.map { .done([$0]) } ?? .none
    case .escape, .control("c"), .control("g"), .control("q"):
      return .cancelled
    default:
      break
    }
    return .none
  }

  /// Returns `marked` with every `shown` item marked if it was not, unmarked if it was, the hidden ones kept, the
  /// newly marked ones after the others: what ⌃R (⌘R in nailgun's picker) does in a multiselect.
  public static func inverted(shown: [Int], marked: [Int]) -> [Int] {
    return marked.filter { !shown.contains($0) } + shown.filter { !marked.contains($0) }
  }

  /// Returns `marked` with every `shown` item unmarked when all of them are marked, else with them all marked, the
  /// newly marked ones after the others: what ⇧⇥ and ⌃A do in a multiselect.
  public static func toggledAll(shown: [Int], marked: [Int]) -> [Int] {
    if shown.allSatisfy(marked.contains) {
      return marked.filter { !shown.contains($0) }
    }
    return marked + shown.filter { !marked.contains($0) }
  }

  private mutating func toggleHighlighted() {
    guard let item = highlighted else {
      return
    }
    if marked.contains(item) {
      marked.removeAll { $0 == item }
    } else {
      marked.append(item)
    }
  }

  private mutating func move(by offset: Int) {
    guard !rows.isEmpty else {
      cursor = 0
      return
    }
    cursor = min(max(cursor + offset, 0), rows.count - 1)
  }

  /// Returns the keys in `bytes` read from a terminal, an unknown escape sequence ignored.
  public static func keys(_ bytes: [UInt8]) -> [PickerKey] {
    var keys: [PickerKey] = []
    var index = 0
    let sequences: [([UInt8], PickerKey)] = [
      (Array("[A".utf8), .up), (Array("[B".utf8), .down), (Array("OA".utf8), .up), (Array("OB".utf8), .down),
      (Array("[C".utf8), .right), (Array("[D".utf8), .left), (Array("OC".utf8), .right), (Array("OD".utf8), .left),
      (Array("[5~".utf8), .pageUp), (Array("[6~".utf8), .pageDown), (Array("[H".utf8), .home),
      (Array("[F".utf8), .end), (Array("[1~".utf8), .home), (Array("[4~".utf8), .end), (Array("[Z".utf8), .shiftTab),
      (Array("[27;5;13~".utf8), .controlEnter), (Array("[13;5u".utf8), .controlEnter),
    ]
    while index < bytes.count {
      let byte = bytes[index]
      switch byte {
      case 0x1B:
        let rest = Array(bytes[(index + 1)...])
        if let (sequence, key) = sequences.first(where: { rest.starts(with: $0.0) }) {
          keys.append(key)
          index += 1 + sequence.count
          continue
        }
        if rest.first == UInt8(ascii: "[") || rest.first == UInt8(ascii: "O") {
          var end = 2
          while end < rest.count, !(0x40...0x7E).contains(rest[end]) {
            end += 1
          }
          index += 2 + end
          continue
        }
        keys.append(.escape)
        index += 1
      case 0x0D, 0x0A:
        keys.append(.enter)
        index += 1
      case 0x09:
        keys.append(.tab)
        index += 1
      case 0x7F, 0x08:
        keys.append(.backspace)
        index += 1
      case 0x01...0x1A:
        keys.append(.control(Character(Unicode.Scalar(byte + 0x60))))
        index += 1
      default:
        var length = 1
        if byte >= 0xF0 {
          length = 4
        } else if byte >= 0xE0 {
          length = 3
        } else if byte >= 0xC0 {
          length = 2
        }
        let end = min(index + length, bytes.count)
        if let text = String(bytes: bytes[index..<end], encoding: .utf8), let character = text.first {
          keys.append(.character(character))
        }
        index = end
      }
    }
    return keys
  }
}
