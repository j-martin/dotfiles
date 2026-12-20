import Foundation
import Testing

@testable import NailgunCore

@Suite struct DictationVocabularyTests {
  private let vocabulary = DictationVocabulary(
    words: ["mise", "Herdr"],
    replacements: DictationReplacements([("crying emoji", "😭"), ("fire", "🔥")]),
    source: "/tmp/emojis.yaml")

  @Test func listsTheWordsThenTheReplacementsSorted() {
    #expect(
      vocabulary.text() == """
        Words, biased toward when decoding (2, nailgun.yaml snippets.vocabulary.words):
          mise
          Herdr

        Replacements, applied when pasting (2, /tmp/emojis.yaml):
          crying emoji  →  😭
          fire          →  🔥
        """)
  }

  @Test func saysWhenASectionIsEmpty() {
    let empty = DictationVocabulary(words: [], replacements: DictationReplacements([]), source: nil)
    #expect(empty.text().contains("(none)"))
    #expect(empty.text().contains("no snippets.vocabulary.source"))
  }

  @Test func printsJSON() throws {
    let object = try JSONSerialization.jsonObject(with: Data(vocabulary.json().utf8)) as? [String: Any]
    #expect(object?["words"] as? [String] == ["mise", "Herdr"])
    #expect((object?["replacements"] as? [[String: String]])?.first == ["spoken": "crying emoji", "text": "😭"])
  }
}
