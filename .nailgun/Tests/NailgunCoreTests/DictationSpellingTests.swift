import NailgunCore
import Testing

@Suite struct DictationSpellingTests {
  @Test func spellWritesTheLettersAfterItAsOneLowercaseWord() {
    #expect(DictationSpelling.apply("Run spell S H F M T now.", lowercaseCapitals: false) == "Run shfmt now.")
    #expect(DictationSpelling.apply("Spell SHFMT.", lowercaseCapitals: false) == "shfmt.")
    #expect(
      DictationSpelling.apply("Save it as spell, C-S-V, please", lowercaseCapitals: false)
        == "Save it as csv, please")
  }

  @Test func spellBacktickWritesTheWordInBackticks() {
    #expect(DictationSpelling.apply("Use spell backtick C S V.", lowercaseCapitals: false) == "Use `csv`.")
    #expect(DictationSpelling.apply("Use spell, back tick, CSV here", lowercaseCapitals: false) == "Use `csv` here")
  }

  @Test func spellLeavesOrdinaryWordsAlone() {
    #expect(DictationSpelling.apply("I can't spell it right.", lowercaseCapitals: false) == "I can't spell it right.")
    #expect(DictationSpelling.apply("A spell checker", lowercaseCapitals: false) == "A spell checker")
  }

  @Test func capitalsStayAsHeardUnlessLowercased() {
    #expect(DictationSpelling.apply("Export the CSV file", lowercaseCapitals: false) == "Export the CSV file")
    #expect(DictationSpelling.apply("Export the CSV file", lowercaseCapitals: true) == "Export the csv file")
    #expect(DictationSpelling.apply("Run S H F M T.", lowercaseCapitals: true) == "Run shfmt.")
  }

  @Test func lowercasingKeepsTheVocabularyAndI() {
    #expect(
      DictationSpelling.apply("Open the PR, I said", lowercaseCapitals: true, keep: ["PR"])
        == "Open the PR, I said")
    #expect(DictationSpelling.apply("Open a PR", lowercaseCapitals: true) == "Open a pr")
  }

  @Test func automaticLowercasesOnlyOnACommandLine() {
    #expect(DictationSpelling.automatic.lowercasesCapitals(commandLine: true))
    #expect(!DictationSpelling.automatic.lowercasesCapitals(commandLine: false))
    #expect(DictationSpelling.lowercase.lowercasesCapitals(commandLine: false))
    #expect(!DictationSpelling.heard.lowercasesCapitals(commandLine: true))
    #expect(DictationSpelling.automatic.next == .lowercase)
  }
}
