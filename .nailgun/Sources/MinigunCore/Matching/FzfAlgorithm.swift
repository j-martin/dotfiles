import Foundation

// A port of fzf's matching (https://github.com/junegunn/fzf, MIT, `src/algo/algo.go`) with its default scheme, forward
// only, without its speed-ups (prefilter, slabs, one- and two-character fast paths), which return the same results.

/// fzf's matching functions over Unicode scalars.
enum FzfAlgorithm {
  struct Result: Equatable {
    var start: Int
    var end: Int
    var score: Int
    /// Matched scalar offsets, ascending; nil when the function does not compute them.
    var positions: [Int]?

    static let none = Result(start: -1, end: -1, score: 0, positions: nil)
  }

  static let scoreMatch = 16
  static let scoreGapStart = -3
  static let scoreGapExtension = -1
  static let bonusBoundary = scoreMatch / 2
  static let bonusNonWord = scoreMatch / 2
  static let bonusCamel123 = bonusBoundary + scoreGapExtension
  static let bonusConsecutive = -(scoreGapStart + scoreGapExtension)
  static let bonusFirstCharMultiplier = 2
  static let bonusBoundaryWhite = bonusBoundary + 2
  static let bonusBoundaryDelimiter = bonusBoundary + 1

  enum CharClass: Int {
    case white, nonWord, delimiter, lower, upper, letter, number
  }

  static let delimiterChars: Set<UInt32> = Set("/,:;|".unicodeScalars.map(\.value))
  static let whiteChars: Set<UInt32> = [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0xA0]
  static let initialCharClass = CharClass.white

  static func charClass(_ char: Unicode.Scalar) -> CharClass {
    let value = char.value
    if value < 128 {
      switch value {
      case 0x61...0x7A: return .lower
      case 0x41...0x5A: return .upper
      case 0x30...0x39: return .number
      default:
        if whiteChars.contains(value) {
          return .white
        }
        return delimiterChars.contains(value) ? .delimiter : .nonWord
      }
    }
    let properties = char.properties
    if properties.isLowercase {
      return .lower
    }
    if properties.isUppercase {
      return .upper
    }
    if properties.numericType != nil {
      return .number
    }
    if properties.isAlphabetic {
      return .letter
    }
    if properties.isWhitespace {
      return .white
    }
    return delimiterChars.contains(value) ? .delimiter : .nonWord
  }

  static func bonus(_ previous: CharClass, _ current: CharClass) -> Int {
    if current.rawValue >= CharClass.nonWord.rawValue {
      switch previous {
      case .white: return bonusBoundaryWhite
      case .delimiter: return bonusBoundaryDelimiter
      case .nonWord: return bonusBoundary
      default: break
      }
    }
    if previous == .lower && current == .upper || previous != .number && current == .number {
      return bonusCamel123
    }
    switch current {
    case .nonWord, .delimiter: return bonusNonWord
    case .white: return bonusBoundaryWhite
    default: return 0
    }
  }

  static func bonus(at index: Int, in text: [Unicode.Scalar]) -> Int {
    if index == 0 {
      return bonusBoundaryWhite
    }
    return bonus(charClass(text[index - 1]), charClass(text[index]))
  }

  /// Returns `char` lowercased, as fzf does for a case-insensitive search.
  static func lower(_ char: Unicode.Scalar) -> Unicode.Scalar {
    if char.value < 128 {
      return (0x41...0x5A).contains(char.value) ? Unicode.Scalar(char.value + 32)! : char
    }
    let mapping = char.properties.lowercaseMapping.unicodeScalars
    return mapping.count == 1 ? mapping.first! : char
  }

  /// Returns `char` without its accent when it folds to ASCII, e.g. `é` → `e`, like fzf's normalization of Latin
  /// letters.
  static func normalize(_ char: Unicode.Scalar) -> Unicode.Scalar {
    guard char.value >= 128 else {
      return char
    }
    let base = String(char).decomposedStringWithCanonicalMapping.unicodeScalars.first ?? char
    return base.value < 128 ? base : char
  }

  private static func prepare(_ char: Unicode.Scalar, caseSensitive: Bool, normalize shouldNormalize: Bool)
    -> Unicode.Scalar
  {
    var result = caseSensitive ? char : lower(char)
    if shouldNormalize {
      result = normalize(result)
    }
    return result
  }

  /// The size of fzf's default score matrix (`slab16Size`): `fuzzyMatchV2` falls back to `fuzzyMatchV1` beyond it.
  static let matrixLimit = 100 * 1024

  /// fzf's `FuzzyMatchV2`: the best scoring alignment of `pattern` (lowercase unless `caseSensitive`) as a subsequence
  /// of `text`, or `FuzzyMatchV1`'s for a long text or pattern, as fzf does.
  static func fuzzyMatchV2(caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar])
    -> Result
  {
    let m = pattern.count
    if m == 0 {
      return Result(start: 0, end: 0, score: 0, positions: [])
    }
    let n = text.count
    if m > n {
      return .none
    }
    if n * m > matrixLimit || m > 1000 {
      return fuzzyMatchV1(caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern)
    }
    var h0 = [Int](repeating: 0, count: n)
    var c0 = [Int](repeating: 0, count: n)
    var bonuses = [Int](repeating: 0, count: n)
    var firsts = [Int](repeating: 0, count: m)
    var chars = text

    // Phase 2: bonus of each position, first occurrences, and the first row.
    var maxScore = 0
    var maxScorePosition = 0
    var patternIndex = 0
    var lastIndex = 0
    let first = pattern[0]
    var current = pattern[0]
    var previousH0 = 0
    var previousClass = initialCharClass
    var inGap = false
    for offset in 0..<n {
      var char = chars[offset]
      let charClass = charClass(char)
      if char.value < 128 {
        if !caseSensitive && charClass == .upper {
          char = Unicode.Scalar(char.value + 32)!
        }
      } else {
        if !caseSensitive && charClass == .upper {
          char = lower(char)
        }
        if normalize {
          char = self.normalize(char)
        }
      }
      chars[offset] = char
      let bonus = bonus(previousClass, charClass)
      bonuses[offset] = bonus
      previousClass = charClass
      if char == current {
        if patternIndex < m {
          firsts[patternIndex] = offset
          patternIndex += 1
          current = pattern[min(patternIndex, m - 1)]
        }
        lastIndex = offset
      }
      if char == first {
        let score = scoreMatch + bonus * bonusFirstCharMultiplier
        h0[offset] = score
        c0[offset] = 1
        if m == 1 && score > maxScore {
          maxScore = score
          maxScorePosition = offset
          if bonus >= bonusBoundary {
            break
          }
        }
        inGap = false
      } else {
        h0[offset] = max(previousH0 + (inGap ? scoreGapExtension : scoreGapStart), 0)
        c0[offset] = 0
        inGap = true
      }
      previousH0 = h0[offset]
    }
    if patternIndex != m {
      return .none
    }
    if m == 1 {
      return Result(
        start: maxScorePosition, end: maxScorePosition + 1, score: maxScore, positions: [maxScorePosition])
    }

    // Phase 3: the score matrix, omissions not allowed.
    let f0 = firsts[0]
    let width = lastIndex - f0 + 1
    var h = [Int](repeating: 0, count: width * m)
    var c = [Int](repeating: 0, count: width * m)
    for column in 0..<width {
      h[column] = h0[f0 + column]
      c[column] = c0[f0 + column]
    }
    for patternIndex in 1..<m {
      let f = firsts[patternIndex]
      let char = pattern[patternIndex]
      let row = patternIndex * width
      var inGap = false
      let base = row + f - f0
      h[base - 1] = 0
      for offset in 0..<(lastIndex - f + 1) {
        let column = offset + f
        let hLeft = h[base - 1 + offset]
        var s1 = 0
        let s2 = hLeft + (inGap ? scoreGapExtension : scoreGapStart)
        var consecutive = 0
        if char == chars[column] {
          s1 = h[base - 1 - width + offset] + scoreMatch
          var bonus = bonuses[column]
          consecutive = c[base - 1 - width + offset] + 1
          if consecutive > 1 {
            let firstBonus = bonuses[column - consecutive + 1]
            if bonus >= bonusBoundary && bonus > firstBonus {
              consecutive = 1
            } else {
              bonus = max(bonus, bonusConsecutive, firstBonus)
            }
          }
          if s1 + bonus < s2 {
            s1 += bonuses[column]
            consecutive = 0
          } else {
            s1 += bonus
          }
        }
        c[base + offset] = consecutive
        inGap = s1 < s2
        let score = max(s1, s2, 0)
        if patternIndex == m - 1 && score > maxScore {
          maxScore = score
          maxScorePosition = column
        }
        h[base + offset] = score
      }
    }

    // Phase 4: backtrace for the matched positions.
    var positions: [Int] = []
    var i = m - 1
    var j = maxScorePosition
    var preferMatch = true
    while true {
      let rowStart = i * width
      let j0 = j - f0
      let s = h[rowStart + j0]
      var s1 = 0
      var s2 = 0
      if i > 0 && j >= firsts[i] {
        s1 = h[rowStart - width + j0 - 1]
      }
      if j > firsts[i] {
        s2 = h[rowStart + j0 - 1]
      }
      let row = i
      if s > s1 && (s > s2 || s == s2 && preferMatch) {
        positions.append(j)
        if i == 0 {
          break
        }
        i -= 1
      }
      preferMatch =
        c[rowStart + j0] > 1
        || row + 1 < m && j < lastIndex && j + 1 >= firsts[row + 1] && c[rowStart + width + j0 + 1] > 0
      j -= 1
    }
    return Result(start: j, end: maxScorePosition + 1, score: maxScore, positions: positions.reversed())
  }

  /// fzf's `FuzzyMatchV1`: the first occurrence of `pattern` as a subsequence, shortened from its end, in linear time.
  static func fuzzyMatchV1(caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar])
    -> Result
  {
    guard !pattern.isEmpty else {
      return Result(start: 0, end: 0, score: 0, positions: nil)
    }
    var patternIndex = 0
    var start = -1
    var end = -1
    for index in text.indices {
      let char = prepare(text[index], caseSensitive: caseSensitive, normalize: normalize)
      if char == pattern[patternIndex] {
        if start < 0 {
          start = index
        }
        patternIndex += 1
        if patternIndex == pattern.count {
          end = index + 1
          break
        }
      }
    }
    guard start >= 0, end >= 0 else {
      return .none
    }
    patternIndex -= 1
    var index = end - 1
    while index >= start {
      let char = prepare(text[index], caseSensitive: caseSensitive, normalize: normalize)
      if char == pattern[patternIndex] {
        patternIndex -= 1
        if patternIndex < 0 {
          start = index
          break
        }
      }
      index -= 1
    }
    let (score, positions) = scoreAndPositions(
      caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern, start: start, end: end)
    return Result(start: start, end: end, score: score, positions: positions)
  }

  /// fzf's `calculateScore` with its positions.
  static func scoreAndPositions(
    caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar], start: Int, end: Int
  ) -> (Int, [Int]) {
    var positions: [Int] = []
    var patternIndex = 0
    for index in start..<end where patternIndex < pattern.count {
      if prepare(text[index], caseSensitive: caseSensitive, normalize: normalize) == pattern[patternIndex] {
        positions.append(index)
        patternIndex += 1
      }
    }
    let score = calculateScore(
      caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern, start: start, end: end)
    return (score, positions)
  }

  /// fzf's `calculateScore`: the score of `pattern` matched in order within `text[start..<end]`.
  static func calculateScore(
    caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar], start: Int, end: Int
  ) -> Int {
    var patternIndex = 0
    var score = 0
    var inGap = false
    var consecutive = 0
    var firstBonus = 0
    var previousClass = start > 0 ? charClass(text[start - 1]) : initialCharClass
    for index in start..<end {
      let original = text[index]
      let charClass = charClass(original)
      let char = prepare(original, caseSensitive: caseSensitive, normalize: normalize)
      if patternIndex < pattern.count && char == pattern[patternIndex] {
        score += scoreMatch
        var bonus = bonus(previousClass, charClass)
        if consecutive == 0 {
          firstBonus = bonus
        } else {
          if bonus >= bonusBoundary && bonus > firstBonus {
            firstBonus = bonus
          }
          bonus = max(bonus, firstBonus, bonusConsecutive)
        }
        score += patternIndex == 0 ? bonus * bonusFirstCharMultiplier : bonus
        inGap = false
        consecutive += 1
        patternIndex += 1
      } else {
        score += inGap ? scoreGapExtension : scoreGapStart
        inGap = true
        consecutive = 0
        firstBonus = 0
      }
      previousClass = charClass
    }
    return score
  }

  /// fzf's `ExactMatchNaive` (`'term`) and `ExactMatchBoundary` (`'term'`, `boundary`).
  static func exactMatch(
    caseSensitive: Bool, normalize: Bool, boundary: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar]
  ) -> Result {
    let length = pattern.count
    if length == 0 {
      return Result(start: 0, end: 0, score: 0, positions: nil)
    }
    let n = text.count
    if n < length {
      return .none
    }
    var patternIndex = 0
    var bestPosition = -1
    var bonus = 0
    var boundaryBonus = 0
    var bestBonus = -1
    var index = 0
    while index < n {
      let char = prepare(text[index], caseSensitive: caseSensitive, normalize: normalize)
      var matches = pattern[patternIndex] == char
      if matches {
        if patternIndex == 0 {
          bonus = self.bonus(at: index, in: text)
        }
        if boundary {
          if patternIndex == 0 {
            boundaryBonus = bonus
          }
          matches = boundaryBonus >= bonusBoundary
          if matches && patternIndex == 0 {
            matches = index == 0 || charClass(text[index - 1]).rawValue <= CharClass.delimiter.rawValue
          }
          if matches && patternIndex == length - 1 {
            matches = index == n - 1 || charClass(text[index + 1]).rawValue <= CharClass.delimiter.rawValue
          }
        }
      }
      if matches {
        patternIndex += 1
        if patternIndex == length {
          if bonus > bestBonus {
            bestPosition = index
            bestBonus = bonus
          }
          if bonus >= bonusBoundary {
            break
          }
          index -= patternIndex - 1
          patternIndex = 0
          bonus = 0
        }
      } else {
        index -= patternIndex
        patternIndex = 0
        bonus = 0
      }
      index += 1
    }
    guard bestPosition >= 0 else {
      return .none
    }
    let start = bestPosition - length + 1
    let end = bestPosition + 1
    var score: Int
    if boundary {
      score = bonus
      var deduct = bonus - bonusBoundary + 1
      if start > 0 && text[start - 1] == "_" {
        score -= deduct + 1
        deduct = 1
      }
      if end < n && text[end] == "_" {
        score -= deduct
      }
      score += scoreMatch * length + bonusBoundaryWhite * (length + 1)
    } else {
      score = calculateScore(
        caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern, start: start, end: end)
    }
    return Result(start: start, end: end, score: score, positions: nil)
  }

  static func leadingWhitespaces(_ text: [Unicode.Scalar]) -> Int {
    return text.prefix { $0.properties.isWhitespace }.count
  }

  static func trailingWhitespaces(_ text: [Unicode.Scalar]) -> Int {
    return text.reversed().prefix { $0.properties.isWhitespace }.count
  }

  /// fzf's `PrefixMatch` (`^term`), leading white space ignored unless the pattern starts with some.
  static func prefixMatch(caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar])
    -> Result
  {
    guard let first = pattern.first else {
      return Result(start: 0, end: 0, score: 0, positions: nil)
    }
    let trimmed = first.properties.isWhitespace ? 0 : leadingWhitespaces(text)
    if text.count - trimmed < pattern.count {
      return .none
    }
    for (index, char) in pattern.enumerated()
    where prepare(text[trimmed + index], caseSensitive: caseSensitive, normalize: normalize) != char {
      return .none
    }
    let end = trimmed + pattern.count
    let score = calculateScore(
      caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern, start: trimmed, end: end)
    return Result(start: trimmed, end: end, score: score, positions: nil)
  }

  /// fzf's `SuffixMatch` (`term$`), trailing white space ignored unless the pattern ends with some.
  static func suffixMatch(caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar])
    -> Result
  {
    var trimmed = text.count
    if pattern.last.map({ !$0.properties.isWhitespace }) ?? true {
      trimmed -= trailingWhitespaces(text)
    }
    if pattern.isEmpty {
      return Result(start: trimmed, end: trimmed, score: 0, positions: nil)
    }
    let difference = trimmed - pattern.count
    if difference < 0 {
      return .none
    }
    for (index, char) in pattern.enumerated()
    where prepare(text[index + difference], caseSensitive: caseSensitive, normalize: normalize) != char {
      return .none
    }
    let score = calculateScore(
      caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: pattern, start: difference,
      end: trimmed)
    return Result(start: difference, end: trimmed, score: score, positions: nil)
  }

  /// fzf's `EqualMatch` (`^term$`).
  static func equalMatch(caseSensitive: Bool, normalize: Bool, text: [Unicode.Scalar], pattern: [Unicode.Scalar])
    -> Result
  {
    guard let first = pattern.first, let last = pattern.last else {
      return .none
    }
    let leading = first.properties.isWhitespace ? 0 : leadingWhitespaces(text)
    let trailing = last.properties.isWhitespace ? 0 : trailingWhitespaces(text)
    if text.count - leading - trailing != pattern.count {
      return .none
    }
    for (index, char) in pattern.enumerated() {
      let textChar = prepare(text[leading + index], caseSensitive: caseSensitive, normalize: normalize)
      if (normalize ? self.normalize(char) : char) != textChar {
        return .none
      }
    }
    let score =
      (scoreMatch + bonusBoundaryWhite) * pattern.count + (bonusFirstCharMultiplier - 1) * bonusBoundaryWhite
    return Result(start: leading, end: leading + pattern.count, score: score, positions: nil)
  }
}
