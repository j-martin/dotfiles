import Foundation
import NailgunFoundation

/// The dictation vocabulary of `snippets.vocabulary` in nailgun.yaml: the `words` the model is biased toward when
/// decoding (and whose recall `nailgun dictation fine-tune` reports), and the replacements of its `source` snippets.
public struct DictationVocabulary: Equatable, Sendable {
  public var words: [String]
  public var replacements: DictationReplacements
  /// The snippet file of the replacements, nil without one.
  public var source: String?

  /// Returns the vocabulary of `config`, its source snippets read, nil without `snippets.vocabulary`.
  public static func load(_ config: SnippetsConfig) throws -> DictationVocabulary? {
    guard let vocabulary = config.vocabulary else {
      return nil
    }
    let snippets = try SnippetLoader.loadFile(path: vocabulary.source).0.snippets
    return DictationVocabulary(
      words: vocabulary.words, replacements: DictationReplacements(snippets: snippets), source: vocabulary.source)
  }

  public init(words: [String], replacements: DictationReplacements, source: String?) {
    self.words = words
    self.replacements = replacements
    self.source = source
  }

  public static let usage = """
    Usage: nailgun dictation vocabulary [--output|-o json|yaml]

    List the dictation vocabulary of `snippets.vocabulary` in nailgun.yaml: the words the model is biased toward when
    decoding, then the spoken words of the `source` snippets and what they are replaced with when pasting.

    Options:
      --json    Print it as JSON
    """

  /// Returns the vocabulary as printed, the words then the replacements, each section with its count and origin.
  public func text() -> String {
    var lines = ["Words, biased toward when decoding (\(words.count), nailgun.yaml snippets.vocabulary.words):"]
    lines += words.isEmpty ? ["  (none)"] : words.map { "  " + $0 }
    lines.append("")
    let origin = source.map { Paths.abbreviate($0) } ?? "no snippets.vocabulary.source"
    lines.append("Replacements, applied when pasting (\(replacements.words.count), \(origin)):")
    let width = replacements.words.map(\.word.count).max() ?? 0
    lines +=
      replacements.words.isEmpty
      ? ["  (none)"]
      : replacements.words.sorted { $0.word.localizedStandardCompare($1.word) == .orderedAscending }.map {
        "  " + $0.word.padding(toLength: width, withPad: " ", startingAt: 0) + "  →  " + $0.replacement
      }
    return lines.joined(separator: "\n")
  }

  /// Returns the vocabulary as JSON: `words`, `source` and `replacements`, each `{"spoken", "text"}`.
  public func json() throws -> String {
    let object: [String: Any] = [
      "words": words, "source": source ?? NSNull(),
      "replacements": replacements.words.map { ["spoken": $0.word, "text": $0.replacement] },
    ]
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    return String(decoding: data, as: UTF8.self)
  }
}
