import Foundation
import NailgunCore
import Testing

@Suite struct DictationFineTuningTests {
  @Test func parsesAndEncodesJSONLManifest() throws {
    let raw = """
      {"audio_filepath": "/tmp/a.wav", "duration": 3.1234, "text": "  Install this with mise.  ", "prompt_id": "abc"}

      {"audio_filepath": "/tmp/b.wav", "duration": 5.5, "text": "Open Herdr."}
      """
    let entries = try DictationManifest.parse(raw)
    #expect(entries.count == 2)
    #expect(entries[0].text == "Install this with mise.")
    #expect(entries[1].audioFilepath == "/tmp/b.wav")

    let encoded = try DictationManifest.encode(entries)
    let roundTripped = try DictationManifest.parse(encoded)
    #expect(roundTripped[0].duration == 3.123)
    #expect(roundTripped[1].duration == 5.5)
  }

  @Test func filtersOutOfRangeAndSplitsDeterministicallyWithReplay() throws {
    let entries = [
      DictationEntry(audioFilepath: "/tmp/short.wav", duration: 0.2, text: "too short"),
      DictationEntry(audioFilepath: "/tmp/long.wav", duration: 20.0, text: "too long"),
      DictationEntry(audioFilepath: "/tmp/empty.wav", duration: 3.0, text: "   "),
      DictationEntry(audioFilepath: "/tmp/1.wav", duration: 4.0, text: "one"),
      DictationEntry(audioFilepath: "/tmp/2.wav", duration: 4.0, text: "two"),
      DictationEntry(audioFilepath: "/tmp/3.wav", duration: 4.0, text: "three"),
      DictationEntry(audioFilepath: "/tmp/4.wav", duration: 4.0, text: "four"),
      DictationEntry(audioFilepath: "/tmp/5.wav", duration: 4.0, text: "five"),
    ]
    let replay = [
      DictationEntry(audioFilepath: "/tmp/r1.wav", duration: 5.0, text: "replay one"),
      DictationEntry(audioFilepath: "/tmp/r2.wav", duration: 5.0, text: "replay two"),
    ]
    let first = try DictationManifest.split(entries, valRatio: 0.2, seed: 42, replay: replay, replayRatio: 0.25)
    let second = try DictationManifest.split(entries, valRatio: 0.2, seed: 42, replay: replay, replayRatio: 0.25)
    #expect(first == second)
    #expect(first.validation.count == 1)
    #expect(first.train.count == 5)
    #expect(!first.validation.contains { $0.text.hasPrefix("replay") })
    #expect(first.train.contains { $0.text.hasPrefix("replay") })
  }

  @Test func parsesCLIOptionsAndTrainAlias() throws {
    let parsed = try DictationCLI.parse([
      "fine-tune", "--data-dir", "/tmp/dictation", "--epochs", "10", "--batch-size", "4", "--lr", "0.0001",
      "--no-quantize", "--skip-swap",
    ])
    #expect(parsed.dataDir == "/tmp/dictation")
    #expect(parsed.epochs == 10)
    #expect(parsed.batchSize == 4)
    #expect(parsed.learningRate == 0.0001)
    #expect(!parsed.quantizeEncoder)
    #expect(parsed.skipSwap)
    #expect(!parsed.restore)

    let aliasParsed = try DictationCLI.parse(["train", "--eval-only"])
    #expect(aliasParsed.evalOnly)

    let help = try DictationCLI.parse(["--help"])
    #expect(help.showHelp)
  }

  @Test func rejectsUnknownSubcommandAndInvalidNumbers() {
    #expect(throws: DictationCLI.Failure.unknownSubcommand("bogus")) {
      try DictationCLI.parse(["bogus"])
    }
    #expect(throws: DictationCLI.Failure.invalidValue(option: "--epochs", value: "0")) {
      try DictationCLI.parse(["fine-tune", "--epochs", "0"])
    }
  }
}
