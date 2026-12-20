import Foundation

/// How a dictation writes the letters spelled or heard as capitals, `dictation.spelling`, the model joining spelled
/// letters into a word in capitals ("S H F M T" -> `SHFMT`): "spell" before them always writes them as one word in
/// lowercase (`shfmt`), "spell backtick" in backticks (`` `shfmt` ``); the mode says whether the other words in capitals
/// are lowercased too. ⌥S goes through the modes while dictating.
public enum DictationSpelling: String, Decodable, Equatable, Sendable, CaseIterable {
  /// Lowercased in the `commandLineApps`, as heard elsewhere, where `CSV` or `PR` are prose.
  case automatic
  /// Lowercased everywhere.
  case lowercase
  /// As heard, only "spell" lowercasing.
  case heard

  /// The next one, for ⌥S.
  public var next: DictationSpelling {
    switch self {
    case .automatic: return .lowercase
    case .lowercase: return .heard
    case .heard: return .automatic
    }
  }

  /// How the hint and the options show it.
  public var label: String {
    switch self {
    case .automatic: return "auto"
    case .lowercase: return "lowercase"
    case .heard: return "as heard"
    }
  }

  /// Returns whether the words in capitals are lowercased, for a dictation going to a command line or not.
  public func lowercasesCapitals(commandLine: Bool) -> Bool {
    switch self {
    case .automatic: return commandLine
    case .lowercase: return true
    case .heard: return false
    }
  }

  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let spelling = DictationSpelling(rawValue: text) else {
      throw DecodingError.dataCorrupted(
        DecodingError.Context(
          codingPath: decoder.codingPath,
          debugDescription: "dictation.spelling is automatic, lowercase or heard, not \(text)"))
    }
    self = spelling
  }

  private static let edge = #"(?<![\p{L}\p{N}])"#
  private static let end = #"(?![\p{L}\p{N}])"#
  /// Single letters with spaces, commas, dots or hyphens between them, e.g. `S H F M T` or `C-S-V`.
  private static let letters = #"\#(edge)\p{L}(?:[ ,.\-]+\p{L}\#(end))+"#
  /// A word of at least two capitals and nothing else, e.g. `SHFMT`.
  private static let capitals = #"\#(edge)\p{Lu}{2,}\#(end)"#
  private static let spoken = #"\b(?i:spell)[\s,:]+(?:((?i:back[\s-]?ticks?))[\s,:]+)?(\#(letters)|\#(capitals))"#

  /// Returns `text` with its spelled words written: those after "spell" always, in backticks after "spell
  /// backtick", and, when `lowercaseCapitals`, the other words in capitals and single capitals in a row, except
  /// `keep`, e.g. the vocabulary words, compared ignoring case.
  public static func apply(_ text: String, lowercaseCapitals: Bool, keep: Set<String> = []) -> String {
    var result = replace(spoken, in: text) { groups in
      let word = joined(groups[2])
      return groups[1].isEmpty ? word : "`\(word)`"
    }
    guard lowercaseCapitals else {
      return result
    }
    let kept = Set(keep.map { $0.lowercased() })
    let singles = #"\#(edge)\p{Lu}(?:[ ,.\-]+\p{Lu}\#(end))+"#
    for pattern in [singles, capitals] {
      result = replace(pattern, in: result) { groups in
        let word = joined(groups[0])
        return kept.contains(word) || word == "i" ? groups[0] : word
      }
    }
    return result
  }

  /// Returns the letters of `spelled`, without what is between them, in lowercase.
  private static func joined(_ spelled: String) -> String {
    return String(spelled.filter(\.isLetter)).lowercased()
  }

  /// Returns `text` with each match of `pattern` replaced by what `write` returns from its groups, the whole match
  /// first, an empty string for a group that did not take part.
  private static func replace(_ pattern: String, in text: String, write: ([String]) -> String) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
      return text
    }
    var result = text
    let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    for match in matches.reversed() {
      let groups = (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
      }
      guard let range = Range(match.range, in: result) else {
        continue
      }
      result.replaceSubrange(range, with: write(groups))
    }
    return result
  }
}
