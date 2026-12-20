import NailgunCore
import Testing

@Suite struct DictationTakeTests {
  @Test func joinsTheSegmentAsTheSentenceGoingOn() {
    #expect(DictationTake.joined("Open Herdr", "Now please.") == "Open Herdr now please.")
    #expect(DictationTake.joined("Open Herdr.", "Now please.") == "Open Herdr. Now please.")
    #expect(DictationTake.joined("Open Herdr", "I think.") == "Open Herdr I think.")
    #expect(DictationTake.joined("Open Herdr", "I'm done.") == "Open Herdr I'm done.")
    #expect(DictationTake.joined("Open the", "PR now.") == "Open the PR now.")
    #expect(DictationTake.joined("", "Open.") == "Open.")
    #expect(DictationTake.joined("Open", "") == "Open")
  }

  @Test func fixesTheWordsKeptAndTranscribesOnlyAfterTheCut() {
    var take = DictationTake()
    let words = [
      DictationWords.Word(text: "Open", start: 0.2, end: 0.4), DictationWords.Word(text: "Herdr", start: 0.8, end: 1.0),
    ]
    #expect(take.keep(DictationWords.Cut(seconds: 1.2, kept: "Open Herdr", words: words)) == 1.2)
    #expect(take.text("Now.") == "Open Herdr now.")
    let more = [DictationWords.Word(text: "now", start: 0.1, end: 0.3)]
    #expect(take.keep(DictationWords.Cut(seconds: 0.5, kept: "now", words: more)) == 1.7)
    #expect(take.fixed.map(\.start) == [0.2, 0.8, 1.3])
  }

  @Test func dropsTheFixedWordsOneByOneAtTheirTimings() {
    var take = DictationTake()
    let words = [
      DictationWords.Word(text: "Open", start: 0.2, end: 0.4), DictationWords.Word(text: "Herdr", start: 0.8, end: 1.0),
    ]
    _ = take.keep(DictationWords.Cut(seconds: 1.2, kept: "Open Herdr", words: words))
    #expect(abs((take.dropLastFixed() ?? 0) - 0.6) < 0.0001)
    #expect(take.text("") == "Open")
    #expect(take.dropLastFixed() == 0)
    #expect(take.dropLastFixed() == nil)
    #expect(take.segmentStart == 0)
  }
}
