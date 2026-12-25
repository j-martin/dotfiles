import Foundation

/// Steadies the live transcript, which Parakeet rewrites at every preview: a word two previews in a row agree on,
/// ignoring case and punctuation, is kept, and only the words after the kept ones change. The last word of a preview
/// is never kept, often heard only in part. A kept word still takes the case and punctuation of the latest preview.
public struct DictationStabilizer: Sendable {
  private var kept: [String] = []
  private var previous: [String] = []

  public init() {}

  /// The number of words kept, which no preview changes.
  public var keptCount: Int { kept.count }

  /// Returns the text to show for the preview `text`.
  public mutating func update(_ text: String) -> String {
    let words = Self.words(text)
    var agreed = 0
    while agreed < min(previous.count, words.count - 1), Self.key(previous[agreed]) == Self.key(words[agreed]) {
      agreed += 1
    }
    if agreed > kept.count {
      kept = Array(words.prefix(agreed))
    }
    previous = words
    let shown = kept.indices.map { index in
      index < words.count && Self.key(words[index]) == Self.key(kept[index]) ? words[index] : kept[index]
    }
    return (shown + words.dropFirst(kept.count)).joined(separator: " ")
  }

  /// Returns the text to paste for the final transcription `text` of the segment, which hears it whole: the words the
  /// previews kept, as shown, then the rest of `text`, when `text` starts with them; else `text` as it is, since
  /// matching it against words it does not start with would drop its own, e.g. a first word the previews missed.
  public func final(_ text: String) -> String {
    let words = Self.words(text)
    guard words.count >= kept.count, zip(kept, words).allSatisfy({ Self.key($0) == Self.key($1) }) else {
      return words.joined(separator: " ")
    }
    var copy = self
    return copy.update(text)
  }

  private static func words(_ text: String) -> [String] {
    return text.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// A word without its case and punctuation, to compare two previews.
  private static func key(_ word: String) -> String {
    return DictationWords.key(word)
  }
}
