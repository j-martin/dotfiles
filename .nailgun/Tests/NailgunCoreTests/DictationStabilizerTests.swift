import NailgunCore
import Testing

@Suite struct DictationStabilizerTests {
  @Test func keepsTheWordsTwoPreviewsAgreeOnButTheLast() {
    var stabilizer = DictationStabilizer()
    #expect(stabilizer.update("open her") == "open her")
    #expect(stabilizer.update("open herdr now") == "open herdr now")
    #expect(stabilizer.keptCount == 1)
    #expect(stabilizer.update("open herdr now please") == "open herdr now please")
    #expect(stabilizer.keptCount == 3)
  }

  @Test func showsTheKeptWordsWhenALaterPreviewRewritesThem() {
    var stabilizer = DictationStabilizer()
    _ = stabilizer.update("open herdr now")
    _ = stabilizer.update("open herdr now please")
    #expect(stabilizer.update("opened her now please") == "open herdr now please")
  }

  @Test func takesTheCaseAndPunctuationOfTheLatestPreview() {
    var stabilizer = DictationStabilizer()
    _ = stabilizer.update("open herdr then")
    _ = stabilizer.update("open herdr then go")
    #expect(stabilizer.update("Open Herdr. Then go") == "Open Herdr. Then go")
  }

  @Test func keepsTheFirstWordTheFinalTranscriptionHearsAndThePreviewsMissed() {
    var stabilizer = DictationStabilizer()
    _ = stabilizer.update("hello world")
    _ = stabilizer.update("hello world today")
    #expect(stabilizer.final("so hello world today") == "so hello world today")
  }

  @Test func keepsTheLastWordOfTheFinalTranscription() {
    var stabilizer = DictationStabilizer()
    _ = stabilizer.update("open herdr now")
    _ = stabilizer.update("open herdr now please")
    #expect(stabilizer.final("open herdr now please thanks") == "open herdr now please thanks")
  }

  @Test func pastesTheKeptWordsAsShownWhenTheFinalStartsWithThem() {
    var stabilizer = DictationStabilizer()
    _ = stabilizer.update("Open herdr now")
    _ = stabilizer.update("Open herdr now please")
    #expect(stabilizer.final("open herdr now please") == "open herdr now please")
  }
}
