import Foundation
import NailgunCore
import Testing
import Yams

@Suite struct DictationHistoryTests {
  private func record(_ id: String, corrected: String? = nil) -> DictationRecord {
    return DictationRecord(
      id: id, createdAt: "2026-12-19T10:00:00Z", audioFilepath: "/tmp/\(id).wav", duration: 2.5,
      rawText: "open her door", pastedText: "open her door", correctedText: corrected, app: "com.apple.Notes")
  }

  @Test func roundTripsTheHistoryAsJSONLines() throws {
    let records = [record("a"), record("b", corrected: "Open Herdr")]
    let encoded = try DictationHistory.encode(records)
    #expect(encoded.split(separator: "\n").count == 2)
    #expect(try DictationHistory.parse(encoded + "\n\n") == records)
  }

  @Test func reportsTheLineOfInvalidJSON() {
    #expect(throws: DictationManifest.Failure.self) {
      try DictationHistory.parse("\n{nope}\n")
    }
  }

  @Test func correctsOnlyTheRecordOfTheID() throws {
    let records = [record("a"), record("b")]
    let corrected = try #require(DictationHistory.correcting(records, id: "b", text: "  Open Herdr \n"))
    #expect(corrected[0].correctedText == nil)
    #expect(corrected[1].correctedText == "Open Herdr")
    #expect(
      corrected[1].manifestEntry == DictationEntry(audioFilepath: "/tmp/b.wav", duration: 2.5, text: "Open Herdr"))
  }

  @Test func refusesAnEmptyCorrectionOrAnUnknownID() {
    #expect(DictationHistory.correcting([record("a")], id: "a", text: "  ") == nil)
    #expect(DictationHistory.correcting([record("a")], id: "z", text: "text") == nil)
  }

  @Test func leavesUncorrectedRecordsOutOfTheManifest() {
    #expect(record("a").manifestEntry == nil)
  }

  @Test func upsertsManifestEntriesByAudioFile() {
    let first = DictationEntry(audioFilepath: "/tmp/a.wav", duration: 1, text: "one")
    let other = DictationEntry(audioFilepath: "/tmp/b.wav", duration: 1, text: "two")
    let fixed = DictationEntry(audioFilepath: "/tmp/a.wav", duration: 1, text: "won")
    #expect(DictationManifest.upsert([first], other) == [first, other])
    #expect(DictationManifest.upsert([first, other], fixed) == [fixed, other])
  }

  @Test func putsEveryFileUnderTheDataDirectory() {
    let paths = DictationPaths(dataDir: "/data")
    #expect(paths.wavsDir == "/data/wavs")
    #expect(paths.historyPath == "/data/history.jsonl")
    #expect(paths.rawManifestPath == "/data/raw_manifest.jsonl")
    #expect(paths.modelDir == "/data/model")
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

  @Test func readsTheEnabledWordsWithAReplacementFromTheVocabulary() {
    let vocabulary: [String: Any] = [
      "customWords": [
        ["word": "crying emoji", "replacement": "😭", "isEnabled": true],
        ["word": "smiling emoji", "replacement": "🙂", "isEnabled": false],
        ["word": "Herdr", "isEnabled": true],
      ]
    ]
    #expect(DictationReplacements(vocabulary: vocabulary) == DictationReplacements([("crying emoji", "😭")]))
  }

  @Test func decodesTheSettingsWithDefaults() throws {
    let defaults = try YAMLDecoder().decode(DictationSettings.self, from: "enabled: true")
    #expect(defaults == DictationSettings(enabled: true, key: 99, editKey: 48, dataDir: DictationPaths.defaultDataDir))
    let custom = try YAMLDecoder().decode(
      DictationSettings.self, from: "{key: 118, editKey: 36, dataDir: /data, vocabulary: /v.json}")
    #expect(custom == DictationSettings(enabled: false, key: 118, editKey: 36, dataDir: "/data", vocabulary: "/v.json"))
  }
}

@Suite struct DictationStoreTests {
  private func temporaryStore() throws -> DictationStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString)").path
    return DictationStore(paths: DictationPaths(dataDir: dir))
  }

  private func record(_ id: String) -> DictationRecord {
    return DictationRecord(
      id: id, createdAt: "2026-12-19T10:00:00Z", audioFilepath: "/tmp/\(id).wav", duration: 2,
      rawText: "open her door", pastedText: "open her door")
  }

  @Test func appendsRecordsAndReadsTheLastOne() throws {
    let store = try temporaryStore()
    #expect(try store.last() == nil)
    try store.append(record("a"))
    try store.append(record("b"))
    #expect(try store.records().map(\.id) == ["a", "b"])
    #expect(try store.last()?.id == "b")
  }

  @Test func savesACorrectionInTheHistoryAndTheManifestOnce() throws {
    let store = try temporaryStore()
    try store.append(record("a"))
    try store.append(record("b"))
    #expect(try store.correct(id: "a", text: "Open Herdr") == 1)
    #expect(try store.correct(id: "a", text: "Open Herdr.") == 1)
    #expect(try store.correct(id: "b", text: "Open nailgun") == 2)
    #expect(try store.correct(id: "z", text: "nothing") == nil)
    #expect(try store.records().map(\.correctedText) == ["Open Herdr.", "Open nailgun"])
    let manifest = try DictationManifest.parse(String(contentsOfFile: store.paths.rawManifestPath, encoding: .utf8))
    #expect(manifest.map(\.text) == ["Open Herdr.", "Open nailgun"])
  }
}
