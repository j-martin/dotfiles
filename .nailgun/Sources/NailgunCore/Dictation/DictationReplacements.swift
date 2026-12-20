import Foundation
import MinigunCore

/// The vocabulary replacements applied to a transcript before pasting it, e.g. "crying emoji" -> 😭, from the snippets
/// of `snippets.vocabulary.source`.
public struct DictationReplacements: Equatable, Sendable {
  /// Spoken words and their replacement, the longest words first so they win over the words they contain.
  public private(set) var words: [(word: String, replacement: String)]

  /// Returns the replacements of `words`, the empty ones dropped.
  public init(_ words: [(word: String, replacement: String)]) {
    self.words =
      words
      .filter { !$0.word.trimmingCharacters(in: .whitespaces).isEmpty }
      .sorted { $0.word.count > $1.word.count }
  }

  /// Returns the replacements of the vocabulary snippets: each description and `spoken` word by its text, except the
  /// snippets with `skipVocabulary`.
  public init(snippets: [Snippet]) {
    self.init(
      snippets.flatMap { snippet -> [(word: String, replacement: String)] in
        guard snippet.skipVocabulary != true else {
          return []
        }
        return ([snippet.description].compactMap { $0 } + (snippet.spoken ?? [])).map { ($0, snippet.text) }
      })
  }

  /// Returns `text` with each spoken word, matched whole and ignoring case, replaced.
  public func apply(to text: String) -> String {
    var result = text
    for (word, replacement) in words {
      let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        continue
      }
      result = regex.stringByReplacingMatches(
        in: result, range: NSRange(result.startIndex..., in: result),
        withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }
    return result
  }

  public static func == (lhs: DictationReplacements, rhs: DictationReplacements) -> Bool {
    return lhs.words.elementsEqual(rhs.words) { $0.word == $1.word && $0.replacement == $1.replacement }
  }
}

/// The `dictation` settings of `nailgun.yaml`.
public struct DictationSettings: Decodable, Equatable, Sendable {
  /// Whether the daemon loads the model and listens to `key`.
  public var enabled: Bool
  /// Virtual key code held to dictate, or tapped twice to keep dictating until pressed again or Escape: 99 is F3.
  public var key: Int
  /// Root of the history, clips, training data and fine-tuned model.
  public var dataDir: String

  public init(
    enabled: Bool = false, key: Int = 99, dataDir: String? = nil
  ) {
    self.enabled = enabled
    self.key = key
    self.dataDir = dataDir ?? DictationPaths.defaultDataDir
  }

  enum CodingKeys: String, CodingKey {
    case enabled, key, dataDir
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false,
      key: try container.decodeIfPresent(Int.self, forKey: .key) ?? 99,
      dataDir: try container.decodeIfPresent(String.self, forKey: .dataDir).map(Paths.expand))
  }
}
