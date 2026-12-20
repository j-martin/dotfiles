import Foundation

/// The words of a transcript in its tokens, as Parakeet times them, to cut the clip before its last word.
public enum DictationWords {
  /// A token of a transcript and the second it starts at in the clip.
  public struct Token: Equatable, Sendable {
    public var text: String
    public var start: Double

    public init(text: String, start: Double) {
      self.text = text
      self.start = start
    }
  }

  /// Returns the second the last word of `tokens` starts at, a word starting at its first token or one starting with
  /// whitespace; nil without a word.
  public static func lastWordStart(_ tokens: [Token]) -> Double? {
    var start: Double?
    for (index, token) in tokens.enumerated() where index == 0 || token.text.first?.isWhitespace == true {
      start = token.start
    }
    return start
  }

  /// Returns `text` without its last word, e.g. to show at once what the clip cut before it will be heard as.
  public static func droppingLastWord(_ text: String) -> String {
    var words = text.split(whereSeparator: \.isWhitespace)
    if !words.isEmpty {
      words.removeLast()
    }
    return words.joined(separator: " ")
  }
}
