import Foundation
import MinigunCore

/// The vocabulary replacements applied to a transcript before pasting it, e.g. "crying emoji" -> 😭, read from the
/// `customWords` of the vocabulary file `Vocabulary.build` writes.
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

  /// Returns the enabled custom words of a vocabulary document that have a replacement, the anchor words having none.
  public init(vocabulary: [String: Any]) {
    let entries = (vocabulary["customWords"] as? [[String: Any]]) ?? []
    self.init(
      entries.compactMap { entry in
        guard let word = entry["word"] as? String, let replacement = entry["replacement"] as? String,
          (entry["isEnabled"] as? Bool) ?? true
        else {
          return nil
        }
        return (word, replacement)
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
  /// Virtual key code that, pressed while dictating, stops and edits the transcript before pasting it: 48 is Tab. It is
  /// swallowed then, reaching the apps otherwise.
  public var editKey: Int
  /// Root of the history, clips, training data and fine-tuned model.
  public var dataDir: String
  /// Vocabulary file whose replacements apply to the transcripts, see `DictationReplacements`.
  public var vocabulary: String?

  public init(
    enabled: Bool = false, key: Int = 99, editKey: Int = 48, dataDir: String? = nil, vocabulary: String? = nil
  ) {
    self.enabled = enabled
    self.key = key
    self.editKey = editKey
    self.dataDir = dataDir ?? DictationPaths.defaultDataDir
    self.vocabulary = vocabulary
  }

  enum CodingKeys: String, CodingKey {
    case enabled, key, editKey, dataDir, vocabulary
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false,
      key: try container.decodeIfPresent(Int.self, forKey: .key) ?? 99,
      editKey: try container.decodeIfPresent(Int.self, forKey: .editKey) ?? 48,
      dataDir: try container.decodeIfPresent(String.self, forKey: .dataDir).map(Paths.expand),
      vocabulary: try container.decodeIfPresent(String.self, forKey: .vocabulary).map(Paths.expand))
  }
}
