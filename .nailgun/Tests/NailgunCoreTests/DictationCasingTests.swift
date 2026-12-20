import NailgunCore
import Testing

@Suite struct DictationCasingTests {
  @Test func startsASentenceAfterNothingALineOrAnEnd() {
    #expect(DictationCasing.startsSentence(after: ""))
    #expect(DictationCasing.startsSentence(after: "  "))
    #expect(DictationCasing.startsSentence(after: "Done. "))
    #expect(DictationCasing.startsSentence(after: "Really? "))
    #expect(DictationCasing.startsSentence(after: "nailgun, dictation\n\n"))
    #expect(!DictationCasing.startsSentence(after: "nailgun, "))
    #expect(!DictationCasing.startsSentence(after: "git commit -m '"))
  }

  @Test func lowercasesTheFirstWordButNamesAndI() {
    #expect(DictationCasing.lowercasingFirstWord("Fix the picker.") == "fix the picker.")
    #expect(DictationCasing.lowercasingFirstWord("I fixed it.") == "I fixed it.")
    #expect(DictationCasing.lowercasingFirstWord("I'm done") == "I'm done")
    #expect(DictationCasing.lowercasingFirstWord("PR merged") == "PR merged")
    #expect(DictationCasing.lowercasingFirstWord("GitHub is down") == "GitHub is down")
    #expect(DictationCasing.lowercasingFirstWord("Herdr opens", keep: ["herdr"]) == "Herdr opens")
    #expect(DictationCasing.lowercasingFirstWord("") == "")
  }

  @Test func casesACorrectionAsWhatItReplaces() {
    #expect(DictationCasing.matching("fix the pciker", "Fix the picker") == "fix the picker")
    #expect(DictationCasing.matching("Fix the pciker", "fix the picker") == "Fix the picker")
    #expect(DictationCasing.matching("😉", "wink") == "wink")
  }

  @Test func capitalizesLowercasesOrLeavesTheFirstWord() {
    #expect(DictationCasing.apply("Fix it", capitalize: false) == "fix it")
    #expect(DictationCasing.apply("fix it", capitalize: true) == "Fix it")
    #expect(DictationCasing.apply("Fix it", capitalize: nil) == "Fix it")
  }
}
