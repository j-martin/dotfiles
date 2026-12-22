import Foundation
import NailgunFoundation

/// Where nailgun keeps its dictations, the clips it exports for training and its fine-tuned model.
public struct DictationPaths: Equatable, Sendable {
  /// The default root, `~/.local/share/nailgun/dictation`.
  public static let defaultDataDir = Paths.expand("~/.local/share/nailgun/dictation")

  public var dataDir: String

  /// Returns the paths under `dataDir`.
  public init(dataDir: String = DictationPaths.defaultDataDir) {
    self.dataDir = dataDir
  }

  /// The SQLite database of the dictations and their clips, see `DictationDatabase`.
  public var databasePath: String {
    return (dataDir as NSString).appendingPathComponent("dictations.sqlite")
  }

  /// The fine-tuned CoreML model the daemon transcribes with, instead of the stock one, when it exists.
  public var modelDir: String {
    return (dataDir as NSString).appendingPathComponent("model")
  }

  /// The JSON lines history from before the database, imported once by `DictationHistory.legacy`.
  public var legacyHistoryPath: String {
    return (dataDir as NSString).appendingPathComponent("history.jsonl")
  }

  /// The WAV clips of the legacy history.
  public var legacyWavsDir: String {
    return (dataDir as NSString).appendingPathComponent("wavs")
  }

  /// The training manifest of the legacy history, which the database replaces.
  public var legacyManifestPath: String {
    return (dataDir as NSString).appendingPathComponent("raw_manifest.jsonl")
  }
}

/// One dictation: what the model heard, what was pasted and, once corrected, what was said.
public struct DictationRecord: Equatable, Sendable {
  public var id: String
  /// ISO 8601 time it was recorded.
  public var createdAt: String
  /// Seconds of audio.
  public var duration: Double
  /// The model's transcript, before the vocabulary replacements.
  public var rawText: String
  /// What was pasted: `rawText`, or its edit, with the vocabulary replacements; empty when nothing was.
  public var pastedText: String
  /// What was actually said, confirmed or edited from `rawText`, nil until corrected.
  public var correctedText: String?
  /// Bundle identifier of the app it was pasted into.
  public var app: String?
  /// File extension of the encoding of its clip, e.g. `flac`.
  public var audioFormat: String

  public init(
    id: String, createdAt: String, duration: Double, rawText: String, pastedText: String,
    correctedText: String? = nil, app: String? = nil, audioFormat: String = "flac"
  ) {
    self.id = id
    self.createdAt = createdAt
    self.duration = duration
    self.rawText = rawText
    self.pastedText = pastedText
    self.correctedText = correctedText
    self.app = app
    self.audioFormat = audioFormat
  }
}

/// The JSON lines history from before the database.
public enum DictationHistory {
  /// A dictation of the legacy history, its clip a WAV file.
  public struct Legacy: Equatable, Sendable {
    public var record: DictationRecord
    public var audioFilepath: String
  }

  private struct Line: Decodable {
    var id: String
    var createdAt: String
    var audioFilepath: String
    var duration: Double
    var rawText: String
    var pastedText: String
    var correctedText: String?
    var app: String?
  }

  /// Decodes the legacy history, skipping blank lines.
  public static func legacy(_ content: String) throws -> [Legacy] {
    let decoder = JSONDecoder()
    var dictations: [Legacy] = []
    for (index, line) in content.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty {
        continue
      }
      do {
        let decoded = try decoder.decode(Line.self, from: Data(trimmed.utf8))
        dictations.append(
          Legacy(
            record: DictationRecord(
              id: decoded.id, createdAt: decoded.createdAt, duration: decoded.duration, rawText: decoded.rawText,
              pastedText: decoded.pastedText, correctedText: decoded.correctedText, app: decoded.app),
            audioFilepath: decoded.audioFilepath))
      } catch {
        throw DictationManifest.Failure.invalidJSON(line: index + 1, message: "\(error)")
      }
    }
    return dictations
  }
}
