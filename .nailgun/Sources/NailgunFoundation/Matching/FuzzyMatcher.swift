import Foundation

/// How many typos a query term may have, by its length.
public struct TypoTolerance: Equatable, Sendable {
  /// Terms at least this long allow one typo.
  public var oneTypoLength: Int
  /// Terms at least this long allow two typos.
  public var twoTyposLength: Int

  /// The usual search-engine thresholds: one typo from 4 characters, two from 8.
  public static let standard = TypoTolerance(oneTypoLength: 4, twoTyposLength: 8)
  /// No typos allowed: fzf's results only.
  public static let none = TypoTolerance(oneTypoLength: .max, twoTyposLength: .max)

  /// Returns the tolerance.
  public init(oneTypoLength: Int, twoTyposLength: Int) {
    self.oneTypoLength = oneTypoLength
    self.twoTyposLength = twoTyposLength
  }

  /// Returns how many typos a term of `length` characters may have.
  public func allowed(_ length: Int) -> Int {
    if length >= twoTyposLength {
      return 2
    }
    return length >= oneTypoLength ? 1 : 0
  }
}

/// How an item matched a query.
public struct FuzzyMatch: Equatable, Sendable {
  /// fzf's score, higher is better.
  public var score: Int
  /// The typos of the terms only the typo pass matched; 0 for an fzf match.
  public var typos: Int
  /// The matched Unicode scalar offsets of the item's text, ascending, for highlighting.
  public var positions: [Int]
  /// Whether the item holds the whole query as typed, case and accents ignored (see `FuzzyQuery.matchesExactly`).
  public var exact = false

  /// Returns whether `self` ranks before `other`: an exact match of the whole query first, then fzf matches, then fewer
  /// typos, then a higher score.
  public func ranks(before other: FuzzyMatch) -> Bool {
    if exact != other.exact {
      return exact
    }
    if typos != other.typos {
      return typos < other.typos
    }
    return score > other.score
  }
}

/// A query in fzf's extended syntax: space-separated terms all matching, `|` between alternatives, `'exact`,
/// `'boundary'`, `^prefix`, `suffix$`, `^equal$`, `!negated`, case and accents ignored, with typos tolerated in fuzzy
/// terms when fzf finds no match.
public struct FuzzyQuery: Sendable {
  enum Kind: Sendable {
    case fuzzy, exact, exactBoundary, prefix, suffix, equal
  }

  struct Term: Sendable {
    var kind: Kind
    var inverse: Bool
    var text: [Unicode.Scalar]
    var normalize: Bool
  }

  let sets: [[Term]]
  public let tolerance: TypoTolerance
  /// The whole query, trimmed, lowercased and normalized, for `matchesExactly`.
  let phrase: [Unicode.Scalar]

  /// Parses `text` like fzf's `parseTerms` with `--ignore-case` and normalization: unlike fzf's smart case, an
  /// uppercase letter does not make a term case-sensitive.
  public init(_ text: String, typos tolerance: TypoTolerance = .standard) {
    self.tolerance = tolerance
    phrase = text.trimmingCharacters(in: .whitespaces).lowercased().unicodeScalars.map(FzfAlgorithm.normalize)
    var trimmed = Substring(text.drop { $0 == " " })
    while trimmed.hasSuffix(" ") && !trimmed.hasSuffix("\\ ") {
      trimmed.removeLast()
    }
    let tokens = trimmed.replacingOccurrences(of: "\\ ", with: "\t").split(separator: " ")
    var sets: [[Term]] = []
    var set: [Term] = []
    var switchSet = false
    var afterBar = false
    for token in tokens {
      var text = token.replacingOccurrences(of: "\t", with: " ").lowercased()
      let normalize = text.unicodeScalars.map(FzfAlgorithm.normalize) == Array(text.unicodeScalars)
      if !set.isEmpty && !afterBar && text == "|" {
        switchSet = false
        afterBar = true
        continue
      }
      afterBar = false
      var kind = Kind.fuzzy
      var inverse = false
      if text.hasPrefix("!") {
        inverse = true
        kind = .exact
        text.removeFirst()
      }
      if text != "$" && text.hasSuffix("$") {
        kind = .suffix
        text.removeLast()
      }
      if text.count > 2 && text.hasPrefix("'") && text.hasSuffix("'") {
        kind = .exactBoundary
        text = String(text.dropFirst().dropLast())
      } else if text.hasPrefix("'") {
        kind = inverse ? .fuzzy : .exact
        text.removeFirst()
      } else if text.hasPrefix("^") {
        kind = kind == .suffix ? .equal : .prefix
        text.removeFirst()
      }
      guard !text.isEmpty else {
        continue
      }
      if switchSet {
        sets.append(set)
        set = []
      }
      var scalars = Array(text.unicodeScalars)
      if normalize {
        scalars = scalars.map(FzfAlgorithm.normalize)
      }
      set.append(
        Term(kind: kind, inverse: inverse, text: scalars, normalize: normalize))
      switchSet = true
    }
    if !set.isEmpty {
      sets.append(set)
    }
    self.sets = sets
  }

  /// Whether the query has no term, every item matching.
  public var isEmpty: Bool {
    return sets.isEmpty
  }

  /// Returns how `text` matches, nil when it does not.
  public func match(_ text: String) -> FuzzyMatch? {
    return match(scalars: Array(text.unicodeScalars))
  }

  /// Returns how a text, its unicode scalars `scalars`, matches, nil when it does not: `match` without converting it,
  /// for a text searched again and again (`FuzzyIndex`).
  public func match(scalars: [Unicode.Scalar]) -> FuzzyMatch? {
    var total = 0
    var typos = 0
    var positions: [Int] = []
    for set in sets {
      if let (score, matched) = Self.match(set, in: scalars) {
        total += score
        positions += matched
      } else if let (count, matched) = typoMatch(set, in: scalars) {
        typos += count
        positions += matched
      } else {
        return nil
      }
    }
    return FuzzyMatch(
      score: total, typos: typos, positions: Array(Set(positions)).sorted(), exact: matchesExactly(scalars))
  }

  /// Whether `text` holds the whole query as typed, its syntax read as text, case and accents ignored.
  func matchesExactly(_ text: [Unicode.Scalar]) -> Bool {
    guard !phrase.isEmpty else {
      return false
    }
    return FzfAlgorithm.exactMatch(caseSensitive: false, normalize: true, boundary: false, text: text, pattern: phrase)
      .start >= 0
  }

  /// fzf's `extendedMatch` of one set: its first matching term, an inverse term matching when its text is absent.
  static func match(_ set: [Term], in text: [Unicode.Scalar]) -> (Int, [Int])? {
    for term in set {
      let result = run(term, on: text)
      if result.start >= 0 {
        if term.inverse {
          continue
        }
        return (result.score, result.positions ?? Array(result.start..<result.end))
      } else if term.inverse {
        return (0, [])
      }
    }
    return nil
  }

  static func run(_ term: Term, on text: [Unicode.Scalar]) -> FzfAlgorithm.Result {
    let normalize = term.normalize
    switch term.kind {
    case .fuzzy:
      return FzfAlgorithm.fuzzyMatchV2(
        caseSensitive: false, normalize: normalize, text: text, pattern: term.text)
    case .exact, .exactBoundary:
      return FzfAlgorithm.exactMatch(
        caseSensitive: false, normalize: normalize, boundary: term.kind == .exactBoundary, text: text,
        pattern: term.text)
    case .prefix:
      return FzfAlgorithm.prefixMatch(
        caseSensitive: false, normalize: normalize, text: text, pattern: term.text)
    case .suffix:
      return FzfAlgorithm.suffixMatch(
        caseSensitive: false, normalize: normalize, text: text, pattern: term.text)
    case .equal:
      return FzfAlgorithm.equalMatch(caseSensitive: false, normalize: normalize, text: text, pattern: term.text)
    }
  }

  /// Texts longer than this are not searched for typos, keeping a search through long texts (e.g. clips) fast.
  public static let typoTextLimit = 2000

  /// Returns the fewest typos with which a plain fuzzy term of `set` matches a word of `text` (or the start of one,
  /// for a word still being typed), and that word's positions.
  func typoMatch(_ set: [Term], in text: [Unicode.Scalar]) -> (Int, [Int])? {
    guard text.count <= Self.typoTextLimit else {
      return nil
    }
    var best: (Int, [Int])?
    for term in set where term.kind == .fuzzy && !term.inverse {
      let allowed = tolerance.allowed(term.text.count)
      guard allowed > 0, Typos.mayMatch(term.text, in: text, limit: allowed, normalize: term.normalize) else {
        continue
      }
      for word in Typos.words(in: text) {
        let candidate = word.map {
          let char = FzfAlgorithm.lower(text[$0])
          return term.normalize ? FzfAlgorithm.normalize(char) : char
        }
        guard let (distance, length) = Typos.prefixDistance(term.text, candidate, limit: allowed) else {
          continue
        }
        if best.map({ distance < $0.0 }) ?? true {
          best = (distance, Array(word.prefix(length)))
        }
      }
    }
    return best
  }
}

/// Edit distances for the typo pass.
enum Typos {
  /// Whether `term` may be within `limit` edits of a word of `text`: each edit loses at most one of the term's
  /// characters, so at least all but `limit` of them must be in `text`. A quick check before the costly distances.
  static func mayMatch(_ term: [Unicode.Scalar], in text: [Unicode.Scalar], limit: Int, normalize: Bool) -> Bool {
    // ASCII characters counted in a table, the others, rare in paths and names, in a dictionary.
    var ascii = [Int](repeating: 0, count: 128)
    var others: [Unicode.Scalar: Int] = [:]
    for char in text {
      let lower = FzfAlgorithm.lower(char)
      let folded = normalize ? FzfAlgorithm.normalize(lower) : lower
      if folded.value < 128 {
        ascii[Int(folded.value)] += 1
      } else {
        others[folded, default: 0] += 1
      }
    }
    var missing = 0
    for char in term {
      if char.value < 128, ascii[Int(char.value)] > 0 {
        ascii[Int(char.value)] -= 1
      } else if char.value >= 128, let count = others[char], count > 0 {
        others[char] = count - 1
      } else {
        missing += 1
        if missing > limit {
          return false
        }
      }
    }
    return true
  }

  /// Returns the scalar offsets of each word of `text`: runs of letters and digits.
  static func words(in text: [Unicode.Scalar]) -> [[Int]] {
    var words: [[Int]] = []
    var current: [Int] = []
    for (index, char) in text.enumerated() {
      let charClass = FzfAlgorithm.charClass(char)
      if [.lower, .upper, .letter, .number].contains(charClass) {
        current.append(index)
      } else if !current.isEmpty {
        words.append(current)
        current = []
      }
    }
    if !current.isEmpty {
      words.append(current)
    }
    return words
  }

  /// Returns the smallest optimal string alignment distance (Damerau-Levenshtein with adjacent transpositions) between
  /// `term` and a prefix of `word` within `limit`, and that prefix's length; nil when every prefix is further.
  static func prefixDistance(_ term: [Unicode.Scalar], _ word: [Unicode.Scalar], limit: Int) -> (Int, Int)? {
    let n = term.count
    let m = word.count
    guard n > 0, m > 0, m >= n - limit else {
      return nil
    }
    var previous2 = [Int](repeating: 0, count: m + 1)
    var previous = Array(0...m)
    var current = [Int](repeating: 0, count: m + 1)
    for i in 1...n {
      current[0] = i
      for j in 1...m {
        let cost = term[i - 1] == word[j - 1] ? 0 : 1
        current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
        if i > 1 && j > 1 && term[i - 1] == word[j - 2] && term[i - 2] == word[j - 1] {
          current[j] = min(current[j], previous2[j - 2] + 1)
        }
      }
      (previous2, previous, current) = (previous, current, previous2)
    }
    var best: (Int, Int)?
    for length in max(1, n - limit)...min(m, n + limit) where previous[length] <= limit {
      if best.map({ previous[length] < $0.0 }) ?? true {
        best = (previous[length], length)
      }
    }
    return best
  }
}

/// Ranks items with a `FuzzyQuery`, shared by the terminal and nailgun pickers.
public enum FuzzyMatcher {
  /// Returns the items of `items` matching `query`, best first: fzf matches by score, then typo matches by typos and
  /// score; ties go to `tiebreak` (a picker's own ranking, e.g. frecency), then the shorter text, then the items'
  /// order. An empty query keeps every item, ordered by `tiebreak` then the items' order.
  public static func rank<Item>(
    _ items: [Item], query: FuzzyQuery, text: (Item) -> String, tiebreak: ((Item, Item) -> Bool)? = nil
  ) -> [(item: Item, match: FuzzyMatch)] {
    var matched: [(index: Int, item: Item, match: FuzzyMatch, length: Int)] = []
    for (index, item) in items.enumerated() {
      let string = text(item)
      if query.isEmpty {
        matched.append((index, item, FuzzyMatch(score: 0, typos: 0, positions: []), 0))
      } else if let match = query.match(string) {
        matched.append((index, item, match, string.unicodeScalars.count))
      }
    }
    return sorted(matched, tiebreak: tiebreak)
  }

  /// Returns the items of `index` among `candidates` (indexes into it) matching `query`, ranked as `rank` ranks them,
  /// matched on every core.
  public static func rank(
    _ index: FuzzyIndex, candidates: [Int], query: FuzzyQuery, tiebreak: ((Int, Int) -> Bool)? = nil
  ) -> [(item: Int, match: FuzzyMatch)] {
    let found = index.matches(query, among: candidates)
    return sorted(
      found.enumerated().map {
        (index: $0.offset, item: $0.element.item, match: $0.element.match, length: $0.element.length)
      },
      tiebreak: tiebreak)
  }

  /// Returns `matched` best first: fzf matches by score, then typo matches by typos and score; ties go to `tiebreak`,
  /// then the shorter text, then their order.
  private static func sorted<Item>(
    _ matched: [(index: Int, item: Item, match: FuzzyMatch, length: Int)], tiebreak: ((Item, Item) -> Bool)?
  ) -> [(item: Item, match: FuzzyMatch)] {
    var matched = matched
    matched.sort { left, right in
      if left.match.ranks(before: right.match) {
        return true
      }
      if right.match.ranks(before: left.match) {
        return false
      }
      if let tiebreak {
        if tiebreak(left.item, right.item) {
          return true
        }
        if tiebreak(right.item, left.item) {
          return false
        }
      }
      if left.length != right.length {
        return left.length < right.length
      }
      return left.index < right.index
    }
    return matched.map { ($0.item, $0.match) }
  }

  /// Returns the items of `items` matching `query` in their order (e.g. clipboard recency), those holding the whole query
  /// exactly (see `FuzzyMatch.exact`) first: a long text matches most fuzzy queries, burying the item searched for.
  /// With `own`, the item's own text (e.g. a clip's, `text` adding its metadata), the items whose own text holds the
  /// query exactly come first of all: the copies of pages titled after the query bury those holding it otherwise. An
  /// empty query keeps every item.
  public static func exactFirst<Item>(
    _ items: [Item], query: String, text: (Item) -> String, own: ((Item) -> String)? = nil
  ) -> [Item] {
    return exactTiers(items, query: query, text: text, own: own).flatMap { $0 }
  }

  /// Returns the tiers of `exactFirst`, each in the order of `items`: those whose `own` text holds `query` exactly,
  /// the other exact matches, then the other matches, so pickers listing several kinds of items (e.g. clips and
  /// snippets) can interleave them tier by tier. An empty query puts every item in the last tier.
  public static func exactTiers<Item>(
    _ items: [Item], query: String, text: (Item) -> String, own: ((Item) -> String)? = nil
  ) -> [[Item]] {
    let parsed = parsed(query)
    guard !parsed.isEmpty else {
      return [[], [], items]
    }
    var ownExact: [Item] = []
    var exact: [Item] = []
    var others: [Item] = []
    for item in items {
      guard let match = parsed.match(text(item)) else {
        continue
      }
      if !match.exact {
        others.append(item)
      } else if let own, parsed.match(own(item))?.exact == true {
        ownExact.append(item)
      } else {
        exact.append(item)
      }
    }
    return [ownExact, exact, others]
  }

  /// Returns `first` and `second`, two lists of `exactTiers`, merged tier by tier, `first`'s items before `second`'s
  /// in each tier.
  public static func interleave<Item>(_ first: [[Item]], _ second: [[Item]]) -> [Item] {
    return (0..<max(first.count, second.count)).flatMap { tier in
      (first.indices.contains(tier) ? first[tier] : []) + (second.indices.contains(tier) ? second[tier] : [])
    }
  }

  /// Returns whether `text` matches `query`, for the pickers that keep their own order (e.g. clipboard recency). The
  /// last query is parsed once.
  public static func matches(_ text: String, query: String) -> Bool {
    return parsed(query).isEmpty || parsed(query).match(text) != nil
  }

  private static let cache = QueryCache()

  private static func parsed(_ query: String) -> FuzzyQuery {
    return cache.query(query)
  }

  /// Returns `positions` (scalar offsets of `text`) as ranges of `text`, merging adjacent ones, for highlighting.
  public static func ranges(of positions: [Int], in text: String) -> [Range<String.Index>] {
    let scalars = text.unicodeScalars
    var indices: [String.Index] = []
    indices.reserveCapacity(scalars.count + 1)
    var index = scalars.startIndex
    while index != scalars.endIndex {
      indices.append(index)
      index = scalars.index(after: index)
    }
    indices.append(scalars.endIndex)
    var ranges: [Range<String.Index>] = []
    var start: Int?
    var previous = -2
    for position in positions.sorted() where position < scalars.count {
      if position != previous + 1, let first = start {
        ranges.append(indices[first]..<indices[previous + 1])
        start = nil
      }
      if start == nil {
        start = position
      }
      previous = position
    }
    if let first = start {
      ranges.append(indices[first]..<indices[previous + 1])
    }
    return ranges
  }
}

/// The last parsed query, shared across threads.
private final class QueryCache: @unchecked Sendable {
  private let lock = NSLock()
  private var last: (String, FuzzyQuery)?

  func query(_ text: String) -> FuzzyQuery {
    lock.lock()
    defer { lock.unlock() }
    if let last, last.0 == text {
      return last.1
    }
    let query = FuzzyQuery(text)
    last = (text, query)
    return query
  }
}

/// Texts searched again and again, e.g. a picker's items as its query is typed: each converted once to the unicode
/// scalars the matching reads, and matched on every core.
public struct FuzzyIndex: Sendable {
  private let texts: [[Unicode.Scalar]]

  /// The number of texts.
  public var count: Int { texts.count }

  /// Returns the index of `texts`.
  public init(_ texts: [String]) {
    self.texts = texts.map { Array($0.unicodeScalars) }
  }

  /// Returns the texts among `candidates` (indexes of `texts`, in their order) matching `query`, with how and their
  /// length; every candidate when the query is empty.
  public func matches(_ query: FuzzyQuery, among candidates: [Int]) -> [(item: Int, match: FuzzyMatch, length: Int)] {
    guard !query.isEmpty else {
      return candidates.map { ($0, FuzzyMatch(score: 0, typos: 0, positions: []), 0) }
    }
    let chunks = max(1, min(ProcessInfo.processInfo.activeProcessorCount * 4, candidates.count / 500))
    let size = (candidates.count + chunks - 1) / max(chunks, 1)
    let results = ChunkResults(count: chunks)
    let texts = self.texts
    DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
      var found: [(item: Int, match: FuzzyMatch, length: Int)] = []
      let start = chunk * size
      for position in start..<min(start + size, candidates.count) {
        let item = candidates[position]
        if let match = query.match(scalars: texts[item]) {
          found.append((item, match, texts[item].count))
        }
      }
      results.set(chunk, found)
    }
    return results.joined()
  }
}

/// The matches of each chunk of `FuzzyIndex.matches`, written from the threads matching them.
private final class ChunkResults: @unchecked Sendable {
  private let lock = NSLock()
  private var chunks: [[(item: Int, match: FuzzyMatch, length: Int)]]

  init(count: Int) {
    chunks = Array(repeating: [], count: count)
  }

  func set(_ chunk: Int, _ found: [(item: Int, match: FuzzyMatch, length: Int)]) {
    lock.lock()
    chunks[chunk] = found
    lock.unlock()
  }

  func joined() -> [(item: Int, match: FuzzyMatch, length: Int)] {
    lock.lock()
    defer { lock.unlock() }
    return chunks.flatMap { $0 }
  }
}
