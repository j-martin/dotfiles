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

  /// Takes `text` as the transcript now, e.g. once ⌫ dropped its last word, keeping only the kept words it starts
  /// with.
  public mutating func cut(to text: String) {
    let words = Self.words(text)
    var common = 0
    while common < min(kept.count, words.count), Self.key(kept[common]) == Self.key(words[common]) {
      common += 1
    }
    kept = Array(words.prefix(common))
    previous = words
  }

  private static func words(_ text: String) -> [String] {
    return text.split(whereSeparator: \.isWhitespace).map(String.init)
  }

  /// A word without its case and punctuation, to compare two previews.
  private static func key(_ word: String) -> String {
    return word.lowercased().filter { $0.isLetter || $0.isNumber }
  }
}
