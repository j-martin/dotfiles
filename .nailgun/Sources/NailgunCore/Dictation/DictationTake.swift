import Foundation

/// A dictation cut by ⌫: the words kept before the last cut are fixed, with when they were heard, and only the clip
/// after it (the segment) is transcribed again, so the model can no longer rewrite what was kept.
public struct DictationTake: Equatable, Sendable {
  /// The words fixed by the cuts, as shown, with when they were heard in the clip.
  public private(set) var fixed: [DictationWords.Word] = []
  /// The second of the clip the segment starts at, the last cut.
  public private(set) var segmentStart: Double = 0

  public init() {}

  /// Returns the text of the take with `segment`, the transcript of the clip after the last cut, joined to the fixed
  /// words as a sentence going on: its first word in lowercase unless they end a sentence (see `joined`).
  public func text(_ segment: String) -> String {
    return Self.joined(fixed.map(\.text).joined(separator: " "), segment)
  }

  /// Fixes the words `cut` kept of the segment, the segment then starting at the cut. Returns the second of the clip
  /// to cut it at.
  public mutating func keep(_ cut: DictationWords.Cut) -> Double {
    let start = segmentStart
    fixed += cut.words.map { DictationWords.Word(text: $0.text, start: start + $0.start, end: start + $0.end) }
    segmentStart = start + cut.seconds
    return segmentStart
  }

  /// Drops the last fixed word, the segment then starting in the silence before it. Returns the second of the clip to
  /// cut it at, nil without a fixed word.
  public mutating func dropLastFixed() -> Double? {
    guard let last = fixed.popLast() else {
      return nil
    }
    segmentStart = fixed.last.map { max($0.end, ($0.end + last.start) / 2) } ?? 0
    return segmentStart
  }

  /// Returns `fixed` followed by `segment`, the first word of `segment` in lowercase when `fixed` does not end a
  /// sentence, as the model capitalizes the start of every transcript; `I`, its contractions and words in capitals
  /// (e.g. `PR`) are kept as they are.
  public static func joined(_ fixed: String, _ segment: String) -> String {
    let segment = segment.trimmingCharacters(in: .whitespacesAndNewlines)
    let fixed = fixed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !fixed.isEmpty else {
      return segment
    }
    guard !segment.isEmpty else {
      return fixed
    }
    guard let end = fixed.last, !".!?".contains(end) else {
      return fixed + " " + segment
    }
    let first = segment.prefix { !$0.isWhitespace }
    let letters = first.filter(\.isLetter)
    let isI = letters == "I" || first.hasPrefix("I'") || first.hasPrefix("I’")
    guard !isI, letters.count < 2 || letters != letters.uppercased() else {
      return fixed + " " + segment
    }
    return fixed + " " + segment.prefix(1).lowercased() + segment.dropFirst()
  }
}
