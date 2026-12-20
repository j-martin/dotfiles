import NailgunCore
import Testing

@Suite struct DictationWordsTests {
  private func tokens(_ timed: [(String, Double, Double)]) -> [DictationWords.Token] {
    return timed.map { DictationWords.Token(text: $0.0, start: $0.1, end: $0.2) }
  }

  @Test func groupsTheTokensInWords() {
    let heard = tokens([(" open", 0.2, 0.4), (" her", 0.6, 0.7), ("d", 0.7, 0.8), ("r", 0.8, 0.9), (".", 0.9, 1.0)])
    #expect(DictationWords.words(heard).map(\.text) == ["open", "herdr."])
    #expect(DictationWords.words(heard).last?.start == 0.6)
    #expect(DictationWords.words(tokens([("hel", 0.1, 0.2), ("lo", 0.2, 0.3)])).map(\.text) == ["hello"])
  }

  @Test func cutsInTheSilenceBeforeTheLastWordShown() {
    let heard = tokens([(" open", 0.2, 0.4), (" herdr", 0.8, 1.0), (" now", 1.4, 1.6)])
    #expect(
      DictationWords.cut(dropping: "Open Herdr now", heard: heard)
        .map { [abs($0.seconds - 1.2) < 0.0001 ? "1.2" : "\($0.seconds)", $0.kept] } == ["1.2", "Open Herdr"])
  }

  @Test func dropsWhatWasHeardAfterTheWordsShownToo() {
    let heard = tokens([(" open", 0.2, 0.4), (" herdr", 0.8, 1.0), (" now", 1.4, 1.6), (" please", 1.8, 2.0)])
    #expect(
      DictationWords.cut(dropping: "open herdr now", heard: heard)
        .map { [abs($0.seconds - 1.2) < 0.0001 ? "1.2" : "\($0.seconds)", $0.kept] } == ["1.2", "open herdr"])
  }

  @Test func keepsOnlyTheWordsShownThatWhatWasHeardAgreesWith() {
    let heard = tokens([(" open", 0.2, 0.4), (" her", 0.8, 1.0), (" now", 1.4, 1.6)])
    let cut = DictationWords.cut(dropping: "open herdr now", heard: heard)
    #expect(cut?.kept == "open")
    #expect(abs((cut?.seconds ?? 0) - 0.6) < 0.0001)
    #expect(
      DictationWords.cut(dropping: "close herdr", heard: heard) == DictationWords.Cut(seconds: 0, kept: ""))
  }

  @Test func keepsALittleAfterTheLastWordWhenTheDroppedOneWasNotHeardYet() {
    let heard = tokens([(" open", 0.2, 0.4)])
    let cut = DictationWords.cut(dropping: "open herdr", heard: heard)
    #expect(cut?.seconds == 0.5)
    #expect(cut?.words == [DictationWords.Word(text: "open", start: 0.2, end: 0.4)])
  }

  @Test func cutsNothingWhenNothingIsShown() {
    #expect(DictationWords.cut(dropping: " ", heard: []) == nil)
  }
}
