import Foundation
import MinigunCore

/// Where nailgun keeps its dictations, their training data and its fine-tuned model.
public struct DictationPaths: Equatable, Sendable {
  /// The default root, `~/.local/share/nailgun/dictation`.
  public static let defaultDataDir = Paths.expand("~/.local/share/nailgun/dictation")

  public var dataDir: String

  /// Returns the paths under `dataDir`.
  public init(dataDir: String = DictationPaths.defaultDataDir) {
    self.dataDir = dataDir
  }

  /// The 16 kHz mono WAV of each dictation.
  public var wavsDir: String {
    return (dataDir as NSString).appendingPathComponent("wavs")
  }

  /// Every dictation as JSON lines, see `DictationRecord`.
  public var historyPath: String {
    return (dataDir as NSString).appendingPathComponent("history.jsonl")
  }

  /// The corrected dictations `nailgun dictation fine-tune` trains on, as a NeMo JSONL manifest.
  public var rawManifestPath: String {
    return (dataDir as NSString).appendingPathComponent("raw_manifest.jsonl")
  }

  /// The fine-tuned CoreML model the daemon transcribes with, instead of the stock one, when it exists.
  public var modelDir: String {
    return (dataDir as NSString).appendingPathComponent("model")
  }
}

/// One dictation: its clip, what the model heard and, once corrected, what was said.
public struct DictationRecord: Equatable, Sendable, Codable {
  public var id: String
  /// ISO 8601 time it was recorded.
  public var createdAt: String
  public var audioFilepath: String
  /// Seconds of audio.
  public var duration: Double
  /// The model's transcript, before the vocabulary replacements.
  public var rawText: String
  /// What was pasted: `rawText` with the vocabulary replacements.
  public var pastedText: String
  /// What was actually said, confirmed or edited from `rawText`, nil until corrected.
  public var correctedText: String?
  /// Bundle identifier of the app it was pasted into.
  public var app: String?

  public init(
    id: String, createdAt: String, audioFilepath: String, duration: Double, rawText: String, pastedText: String,
    correctedText: String? = nil, app: String? = nil
  ) {
    self.id = id
    self.createdAt = createdAt
    self.audioFilepath = audioFilepath
    self.duration = duration
    self.rawText = rawText
    self.pastedText = pastedText
    self.correctedText = correctedText
    self.app = app
  }

  /// The training entry of a corrected dictation, nil before.
  public var manifestEntry: DictationEntry? {
    guard let correctedText else {
      return nil
    }
    return DictationEntry(audioFilepath: audioFilepath, duration: duration, text: correctedText)
  }
}

/// The JSON lines of the dictation history.
public enum DictationHistory {
  /// Decodes the history, skipping blank lines.
  public static func parse(_ content: String) throws -> [DictationRecord] {
    let decoder = JSONDecoder()
    var records: [DictationRecord] = []
    for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty {
        continue
      }
      do {
        records.append(try decoder.decode(DictationRecord.self, from: Data(trimmed.utf8)))
      } catch {
        throw DictationManifest.Failure.invalidJSON(line: index + 1, message: "\(error)")
      }
    }
    return records
  }

  /// Encodes one record as a JSON line, with its newline.
  public static func encode(_ record: DictationRecord) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(record), as: UTF8.self) + "\n"
  }

  /// Encodes every record as JSON lines.
  public static func encode(_ records: [DictationRecord]) throws -> String {
    return try records.map(encode).joined()
  }

  /// Returns `records` with the one of `id` corrected to `text`, trimmed, nil when there is no such record or the
  /// text is empty.
  public static func correcting(_ records: [DictationRecord], id: String, text: String) -> [DictationRecord]? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let index = records.firstIndex(where: { $0.id == id }) else {
      return nil
    }
    var updated = records
    updated[index].correctedText = trimmed
    return updated
  }
}

extension DictationManifest {
  /// Returns `entries` with `entry` replacing the one of the same audio file, else appended.
  public static func upsert(_ entries: [DictationEntry], _ entry: DictationEntry) -> [DictationEntry] {
    var updated = entries
    if let index = updated.firstIndex(where: { $0.audioFilepath == entry.audioFilepath }) {
      updated[index] = entry
    } else {
      updated.append(entry)
    }
    return updated
  }
}
