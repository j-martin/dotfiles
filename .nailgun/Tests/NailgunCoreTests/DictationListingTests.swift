import Foundation
import NailgunCore
import Testing

@Suite struct DictationListingTests {
  private let rows = [
    DictationDatabase.Listed(
      record: DictationRecord(
        id: "a", createdAt: "2026-12-19T22:22:45Z", duration: 9.7, rawText: "open her door",
        pastedText: "Open Herdr", correctedText: "Open Herdr", app: "dev.herdr.app"),
      audioBytes: 110_000),
    DictationDatabase.Listed(
      record: DictationRecord(
        id: "b", createdAt: "2026-12-19T22:30:00Z", duration: 70.2, rawText: "hello", pastedText: "hello"),
      audioBytes: 900_000),
  ]

  @Test func totalsEveryDictationAndTheTrainingData() {
    let totals = DictationListing.Totals(rows, databaseBytes: 2_000_000)
    #expect(totals.dictations == 2)
    #expect(totals.audioBytes == 1_010_000)
    #expect(totals.training == 1)
    #expect(totals.trainingSeconds == 9.7)
    #expect(totals.trainingAudioBytes == 110_000)
  }

  @Test func rendersATableMarkingTheTrainingDataThenTheTotals() {
    let totals = DictationListing.Totals(rows, databaseBytes: 2_000_000)
    let text = DictationListing.render(
      rows, totals: totals, databasePath: "/data/dictations.sqlite", timeZone: TimeZone(identifier: "UTC")!)
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(lines[0] == "When                Length     Audio  ✓  Text")
    #expect(lines[1] == "2026-12-19 22:22     9.7 s    110 KB  ✓  Open Herdr")
    #expect(lines[2] == String(repeating: " ", count: 41) + "heard: open her door")
    #expect(lines[3] == "2026-12-19 22:30  1 min 10 s    900 KB     hello")
    #expect(lines[5] == "2 dictations, 1 min 20 s of audio in 1 MB")
    #expect(lines[6] == "1 for training: 9.7 s in 110 KB")
    #expect(lines[7] == "Database: 2 MB at /data/dictations.sqlite")
  }

  @Test func rendersOnlyTheTotalsWithoutDictations() {
    let text = DictationListing.render([], totals: DictationListing.Totals([], databaseBytes: 0), databasePath: "/d")
    #expect(text.hasPrefix("0 dictations, 0.0 s of audio"))
  }

  @Test func encodesTheDictationsAndTotalsAsJSON() throws {
    let json = try DictationListing.json(rows, totals: DictationListing.Totals(rows, databaseBytes: 1))
    let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    let dictations = try #require(object["dictations"] as? [[String: Any]])
    #expect(dictations.map { $0["training"] as? Bool } == [true, false])
    #expect((object["totals"] as? [String: Any])?["training"] as? Int == 1)
  }

  @Test func parsesTheOptions() throws {
    #expect(try DictationListing.parse(["--training", "--json"]) == .init(training: true, json: true))
    #expect(throws: DictationCLI.Failure.self) { try DictationListing.parse(["--nope"]) }
  }

  @Test func formatsDurations() {
    #expect(DictationListing.duration(9.66) == "9.7 s")
    #expect(DictationListing.duration(315) == "5 min 15 s")
    #expect(DictationListing.duration(3900) == "1 h 5 min")
  }
}

@Suite struct DictationDatabaseListingTests {
  @Test func listsTheSizeOfEachClip() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString)").path
    let database = try DictationDatabase(path: dir + "/d.sqlite")
    try database.insert(
      DictationRecord(id: "a", createdAt: "1", duration: 1, rawText: "x", pastedText: "x"), audio: Data(count: 42))
    #expect(try database.listed().map(\.audioBytes) == [42])
    #expect(DictationDatabase.fileBytes(path: dir + "/d.sqlite") > 0)
  }
}
