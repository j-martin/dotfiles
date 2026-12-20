import Foundation

/// The words of a transcript in its tokens, as Parakeet times them, to cut the clip before the last word shown.
public enum DictationWords {
  /// A token of a transcript and the seconds it starts and ends at in the clip.
  public struct Token: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double? = nil) {
      self.text = text
      self.start = start
      self.end = end ?? start
    }
  }

  /// A word of the tokens, from the start of its first token to the end of its last one.
  public struct Word: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
      self.text = text
      self.start = start
      self.end = end
    }
  }

  /// Where to cut the clip to drop the last word shown, and the text shown once it is cut.
  public struct Cut: Equatable, Sendable {
    /// The second to cut the clip at, in the silence before the word dropped.
    public var seconds: Double
    /// The words shown kept, as they were shown.
    public var kept: String
    /// The words kept, as shown, with when they were heard.
    public var words: [Word]

    public init(seconds: Double, kept: String, words: [Word] = []) {
      self.seconds = seconds
      self.kept = kept
      self.words = words
    }
  }

  /// Returns the words of `tokens`, a word starting at the first token and at each token starting with whitespace.
  public static func words(_ tokens: [Token]) -> [Word] {
    var words: [Word] = []
    for (index, token) in tokens.enumerated() {
      if index == 0 || token.text.first?.isWhitespace == true || words.isEmpty {
        words.append(Word(text: token.text, start: token.start, end: token.end))
      } else {
        words[words.count - 1].text += token.text
        words[words.count - 1].end = token.end
      }
    }
    return words.map { Word(text: $0.text.trimmingCharacters(in: .whitespaces), start: $0.start, end: $0.end) }
      .filter { !$0.text.isEmpty }
  }

  /// Returns where to cut the clip heard as `tokens` to drop the last word of `shown`, the text the user sees: the
  /// words shown before it are kept as long as what was heard agrees with them (ignoring case and punctuation), and
  /// the clip is cut halfway between the last word kept and the next one, so no part of a dropped word is heard again;
  /// everything heard after the words kept is dropped. Nil when nothing is shown.
  public static func cut(dropping shown: String, heard tokens: [Token]) -> Cut? {
    let visible = shown.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !visible.isEmpty else {
      return nil
    }
    let heard = words(tokens)
    var keep = 0
    while keep < min(visible.count - 1, heard.count), key(visible[keep]) == key(heard[keep].text) {
      keep += 1
    }
    let kept = visible.prefix(keep).joined(separator: " ")
    let words = (0..<keep).map { Word(text: visible[$0], start: heard[$0].start, end: heard[$0].end) }
    guard keep > 0 else {
      return Cut(seconds: 0, kept: kept)
    }
    let last = heard[keep - 1]
    guard keep < heard.count else {
      return Cut(seconds: last.end + gapAfterLastWord, kept: kept, words: words)
    }
    return Cut(seconds: max(last.end, (last.end + heard[keep].start) / 2), kept: kept, words: words)
  }

  /// Seconds kept after the last word kept when nothing was heard after it, e.g. a word dropped before it was heard.
  static let gapAfterLastWord = 0.1

  /// A word without its case and punctuation, to compare two transcripts of it.
  public static func key(_ word: String) -> String {
    return word.lowercased().filter { $0.isLetter || $0.isNumber }
  }
}
