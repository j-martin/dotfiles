import Foundation
import NailgunCore
import Testing
import Yams

@Suite struct DictationHistoryTests {
  @Test func readsTheLegacyHistoryWithItsClips() throws {
    let content = """
      {"app":"dev.herdr.app","audioFilepath":"/data/wavs/a.wav","createdAt":"2026-12-19T22:22:45Z","duration":9.5,\
      "id":"a","pastedText":"Open Herdr 😭","rawText":"open her door crying emoji","correctedText":"Open Herdr"}

      {"audioFilepath":"/data/wavs/b.wav","createdAt":"2026-12-19T22:23:00Z","duration":2,"id":"b",\
      "pastedText":"","rawText":"hello"}
      """
    let legacy = try DictationHistory.legacy(content)
    #expect(legacy.map(\.audioFilepath) == ["/data/wavs/a.wav", "/data/wavs/b.wav"])
    #expect(
      legacy[0].record
        == DictationRecord(
          id: "a", createdAt: "2026-12-19T22:22:45Z", duration: 9.5, rawText: "open her door crying emoji",
          pastedText: "Open Herdr 😭", correctedText: "Open Herdr", app: "dev.herdr.app"))
    #expect(legacy[1].record.correctedText == nil)
  }

  @Test func reportsTheLineOfInvalidJSON() {
    #expect(throws: DictationManifest.Failure.self) {
      try DictationHistory.legacy("\n{nope}\n")
    }
  }

  @Test func putsEveryFileUnderTheDataDirectory() {
    let paths = DictationPaths(dataDir: "/data")
    #expect(paths.databasePath == "/data/dictations.sqlite")
    #expect(paths.modelDir == "/data/model")
    #expect(paths.legacyHistoryPath == "/data/history.jsonl")
  }
}

@Suite struct DictationDatabaseTests {
  private func temporaryDatabase() throws -> (DictationDatabase, String) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString)").path
    return (try DictationDatabase(path: dir + "/dictations.sqlite"), dir)
  }

  private func record(_ id: String, at time: String) -> DictationRecord {
    return DictationRecord(
      id: id, createdAt: time, duration: 2.5, rawText: "open her door", pastedText: "open her door",
      app: "com.apple.Notes")
  }

  @Test func importsAnotherDatabaseWithoutReplacingCorrections() throws {
    let (database, _) = try temporaryDatabase()
    let (other, otherDir) = try temporaryDatabase()
    var corrected = record("kept", at: "2026-12-19T10:00:00Z")
    corrected.correctedText = "Open Herdr"
    try database.insert(corrected, audio: Data([1]))
    try database.insert(record("missing", at: "2026-12-19T10:00:01Z"), audio: nil)
    var otherCorrected = corrected
    otherCorrected.correctedText = "open her door"
    try other.insert(otherCorrected, audio: Data([9]))
    var withClip = record("missing", at: "2026-12-19T10:00:01Z")
    withClip.correctedText = "Missing"
    try other.insert(withClip, audio: Data([3]))
    try other.insert(record("new", at: "2026-12-19T10:00:02Z"), audio: Data([4]))

    let counts = try database.importDictations(from: otherDir + "/dictations.sqlite")

    #expect(counts == DictationDatabase.ImportCounts(added: 1, completed: 1, unchanged: 1))
    let listed = try database.listed()
    #expect(listed.map(\.record.id) == ["kept", "missing", "new"])
    #expect(listed.map(\.record.correctedText) == ["Open Herdr", "Missing", nil])
    #expect(listed.map(\.audioBytes) == [1, 1, 1])
    #expect(try database.importDictations(from: otherDir + "/dictations.sqlite").added == 0)
  }

  @Test func refusesToImportWhatIsNotADictationDatabase() throws {
    let (database, dir) = try temporaryDatabase()
    #expect(throws: DictationDatabase.Failure.self) {
      try database.importDictations(from: dir + "/nope.sqlite")
    }
  }

  @Test func savesDictationsAndReadsTheLastOne() throws {
    let (database, _) = try temporaryDatabase()
    #expect(try database.last() == nil)
    try database.insert(record("b", at: "2026-12-19T10:00:01Z"), audio: Data([1]))
    try database.insert(record("a", at: "2026-12-19T10:00:00Z"), audio: Data([2]))
    #expect(try database.records().map(\.id) == ["a", "b"])
    #expect(try database.last() == record("b", at: "2026-12-19T10:00:01Z"))
    #expect(try database.contains(id: "a"))
    #expect(try !database.contains(id: "z"))
  }

  @Test func correctsADictationAndCountsTheCorrectedOnes() throws {
    let (database, _) = try temporaryDatabase()
    try database.insert(record("a", at: "1"), audio: Data([1]))
    try database.insert(record("b", at: "2"), audio: Data([2]))
    #expect(try database.correct(id: "a", text: "  Open Herdr \n") == 1)
    #expect(try database.correct(id: "a", text: "Open Herdr.") == 1)
    #expect(try database.correct(id: "b", text: "Open nailgun") == 2)
    #expect(try database.correct(id: "z", text: "nothing") == nil)
    #expect(try database.correct(id: "a", text: "  ") == nil)
    #expect(try database.records().map(\.correctedText) == ["Open Herdr.", "Open nailgun"])
  }

  @Test func exportsTheClipsOfTheCorrectedDictationsOnly() throws {
    let (database, dir) = try temporaryDatabase()
    try database.insert(record("a", at: "1"), audio: Data([1, 2, 3]))
    try database.insert(record("b", at: "2"), audio: Data([4]))
    try database.correct(id: "a", text: "Open Herdr")
    let entries = try database.exportCorrected(to: dir + "/clips")
    #expect(entries == [DictationEntry(audioFilepath: dir + "/clips/a.flac", duration: 2.5, text: "Open Herdr")])
    #expect(FileManager.default.contents(atPath: dir + "/clips/a.flac") == Data([1, 2, 3]))
  }

  @Test func dropsTheClipsOfTheUncorrectedDictationsButTheLatest() throws {
    let (database, _) = try temporaryDatabase()
    try database.insert(record("a", at: "1"), audio: Data([1]))
    try database.insert(record("b", at: "2"), audio: Data([2]))
    try database.insert(record("c", at: "3"), audio: Data([3]))
    try database.insert(record("d", at: "4"), audio: Data([4]))
    try database.correct(id: "a", text: "Open Herdr")
    #expect(try database.dropClips(keeping: 2) == 1)
    #expect(try database.listed().map(\.hasAudio) == [true, false, true, true])
    #expect(try database.audio(id: "c") == Data([3]))
    #expect(try database.audio(id: "b") == nil)
    #expect(try database.dropClips(keeping: 0) == 1)
    #expect(try database.last()?.id == "d")
  }

  @Test func keepsADictationWithoutItsClipOutOfTheTrainingData() throws {
    let (database, dir) = try temporaryDatabase()
    try database.insert(record("a", at: "1"), audio: Data([1]))
    try database.insert(record("b", at: "2"), audio: nil)
    #expect(try database.last()?.id == "a")
    #expect(try database.correct(id: "b", text: "Open Herdr") == nil)
    #expect(try database.listed().map(\.hasAudio) == [true, false])
    try database.correct(id: "a", text: "Open nailgun")
    #expect(try database.listed().map(\.isTraining) == [true, false])
    #expect(try database.exportCorrected(to: dir + "/clips").map(\.text) == ["Open nailgun"])
  }
}

@Suite struct DictationReplacementsTests {
  @Test func replacesWholeWordsIgnoringCaseLongestFirst() {
    let replacements = DictationReplacements([("emoji", "?"), ("crying emoji", "😭"), ("mise", "`mise`")])
    #expect(replacements.apply(to: "So sad. Crying emoji.") == "So sad. 😭.")
    #expect(replacements.apply(to: "an emoji and premise") == "an ? and premise")
    #expect(replacements.apply(to: "run mise install") == "run `mise` install")
  }

  @Test func keepsTemplateCharactersOfTheReplacementLiteral() {
    let replacements = DictationReplacements([("dollar", "$1\\")])
    #expect(replacements.apply(to: "one dollar") == "one $1\\")
  }

  @Test func readsTheDescribedSnippetsNotSkipped() {
    let snippets = [
      Snippet(trigger: ":cry:", text: "😭", description: "crying emoji"),
      Snippet(trigger: ":x:", text: "x"),
      Snippet(trigger: ":s:", text: "s", description: "skipped", skipVocabulary: true, spoken: ["skip"]),
      Snippet(trigger: ";)", text: "😉", description: "wink emoji", spoken: ["winking emoji"]),
    ]
    #expect(
      DictationReplacements(snippets: snippets)
        == DictationReplacements([("crying emoji", "😭"), ("wink emoji", "😉"), ("winking emoji", "😉")]))
  }

  @Test func decodesTheSettingsWithDefaults() throws {
    let defaults = try YAMLDecoder().decode(DictationSettings.self, from: "enabled: true")
    #expect(defaults == DictationSettings(enabled: true, key: 99, dataDir: DictationPaths.defaultDataDir))
    let custom = try YAMLDecoder().decode(
      DictationSettings.self, from: "{key: 118, dataDir: /data, deleteWords: true}")
    #expect(custom == DictationSettings(enabled: false, key: 118, dataDir: "/data", deleteWords: true))
    #expect(!defaults.deleteWords)
    #expect(defaults.commandLineApps.contains("dev.herdr.app"))
    let apps = try YAMLDecoder().decode(DictationSettings.self, from: "commandLineApps: [org.gnu.Emacs]")
    #expect(apps.commandLineApps == ["org.gnu.Emacs"])
    #expect(defaults.speechThreshold == DictationSpeech.defaultThreshold)
    let off = try YAMLDecoder().decode(DictationSettings.self, from: "speechThreshold: 0")
    #expect(off.speechThreshold == 0)
    #expect(defaults.keepClips == 20)
    #expect(defaults.numbers == .heard)
    #expect(try YAMLDecoder().decode(DictationSettings.self, from: "numbers: digits").numbers == .digits)
    #expect(throws: DecodingError.self) {
      try YAMLDecoder().decode(DictationSettings.self, from: "numbers: roman")
    }
  }

  @Test func goesThroughTheWaysOfWritingNumbers() {
    #expect(DictationNumbers.heard.next == .digits)
    #expect(DictationNumbers.digits.next == .words)
    #expect(DictationNumbers.words.next == .heard)
  }
}

@Suite struct DictationSpeechTests {
  @Test func keepsATranscriptWhenAChunkSoundsLikeAVoice() {
    #expect(DictationSpeech.heard([0.02, 0.7, 0.1], threshold: 0.5))
  }

  @Test func dropsATranscriptWhenNoChunkSoundsLikeAVoice() {
    #expect(!DictationSpeech.heard([0.02, 0.3, 0.1], threshold: 0.5))
  }

  @Test func keepsEveryTranscriptWhenTheCheckIsOffOrCannotTell() {
    #expect(DictationSpeech.heard([0.01], threshold: 0))
    #expect(DictationSpeech.heard([], threshold: 0.5))
  }
}
