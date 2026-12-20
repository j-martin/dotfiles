import NailgunCore
import Testing

@Suite struct DictationWordsTests {
  private func tokens(_ pairs: [(String, Double)]) -> [DictationWords.Token] {
    return pairs.map { DictationWords.Token(text: $0.0, start: $0.1) }
  }

  @Test func findsTheStartOfTheLastWordOfSeveralTokens() {
    let heard = tokens([(" open", 0.2), (" her", 0.6), ("d", 0.8), ("r", 0.9), (".", 1.0)])
    #expect(DictationWords.lastWordStart(heard) == 0.6)
  }

  @Test func takesTheFirstTokenAsAWordWithoutLeadingSpace() {
    #expect(DictationWords.lastWordStart(tokens([("hel", 0.1), ("lo", 0.3)])) == 0.1)
    #expect(DictationWords.lastWordStart([]) == nil)
  }

  @Test func dropsTheLastWordOfAText() {
    #expect(DictationWords.droppingLastWord("open Herdr now.") == "open Herdr")
    #expect(DictationWords.droppingLastWord("open") == "")
    #expect(DictationWords.droppingLastWord("") == "")
  }
}
