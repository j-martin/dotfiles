import Foundation
import NailgunCore
import Testing

@Suite struct DictationFineTuneEstimateTests {
  @Test func averagesTheRunsAndShowsTheProgress() throws {
    let estimate = try #require(DictationFineTuneEstimate(seconds: [500, 700]))
    #expect(estimate.averageSeconds == 600)
    #expect(estimate.expected == "about 10 min (the average of the last 2 runs)")
    #expect(estimate.progress(elapsed: 240) == "▓▓▓▓░░░░░░ 40%, about 6 min left")
  }

  @Test func staysShortOfDoneWhenTheRunTakesLonger() throws {
    let estimate = try #require(DictationFineTuneEstimate(seconds: [60]))
    #expect(estimate.expected == "about 1 min (the last run)")
    #expect(estimate.progress(elapsed: 90) == "▓▓▓▓▓▓▓▓▓░ 99%, longer than usual (1 min on average)")
  }

  @Test func needsARunToEstimate() {
    #expect(DictationFineTuneEstimate(seconds: []) == nil)
    #expect(DictationFineTuneEstimate(seconds: [0]) == nil)
  }

  @Test func namesTheKindOfRun() {
    #expect(DictationFineTuneEstimate.kind(evalOnly: false, skipSwap: false) == "train")
    #expect(DictationFineTuneEstimate.kind(evalOnly: false, skipSwap: true) == "train-only")
    #expect(DictationFineTuneEstimate.kind(evalOnly: true, skipSwap: true) == "eval")
  }

  @Test func writesDurations() {
    #expect(DictationFineTuneEstimate.duration(45) == "45 s")
    #expect(DictationFineTuneEstimate.duration(420) == "7 min")
    #expect(DictationFineTuneEstimate.duration(3900) == "1 h 05 min")
  }

  @Test func readsTheLastRunsOfAKindFromTheDatabase() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let database = try DictationDatabase(path: dir + "/dictations.sqlite")
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for index in 0..<12 {
      try database.recordFineTuneRun(
        kind: "train", startedAt: start.addingTimeInterval(Double(index) * 3600), seconds: Double(index + 1))
    }
    try database.recordFineTuneRun(kind: "eval", startedAt: start, seconds: 99)
    #expect(try database.fineTuneRunSeconds(kind: "train", last: 10) == [12, 11, 10, 9, 8, 7, 6, 5, 4, 3])
    #expect(try database.fineTuneRunSeconds(kind: "eval") == [99])
  }
}
