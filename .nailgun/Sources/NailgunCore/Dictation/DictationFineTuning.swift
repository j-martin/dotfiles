import Foundation
import NailgunFoundation

/// One NeMo-compatible JSONL dictation training manifest entry.
public struct DictationEntry: Equatable, Sendable, Codable {
  public var audioFilepath: String
  public var duration: Double
  public var text: String

  enum CodingKeys: String, CodingKey {
    case audioFilepath = "audio_filepath"
    case duration
    case text
  }

  public init(audioFilepath: String, duration: Double, text: String) {
    self.audioFilepath = audioFilepath
    self.duration = duration
    self.text = text
  }
}

/// Options parsed for `nailgun dictation fine-tune`.
public struct DictationFineTuneOptions: Equatable, Sendable {
  /// Root directory holding `wavs/`, `raw_manifest.jsonl`, `manifests/`, `outputs/`, and `cache/`.
  public var dataDir: String = DictationPaths.defaultDataDir
  /// Optional explicit epoch count (nil lets the NeMo script pick CUDA vs. CPU defaults).
  public var epochs: Int? = nil
  /// Optional explicit batch size.
  public var batchSize: Int? = nil
  /// AdamW learning rate.
  public var learningRate: Double = 3e-5
  /// Fraction of valid clips held out for validation.
  public var valRatio: Double = 0.1
  /// Minimum clip duration in seconds.
  public var minDuration: Double = 0.5
  /// Maximum clip duration in seconds (matches CoreML's fixed 15s window).
  public var maxDuration: Double = 15.0
  /// Deterministic shuffle seed.
  public var seed: UInt64 = 42
  /// Optional general-speech manifest mixed into the training split only.
  public var replayManifest: String? = nil
  /// Fraction of training clips added from `replayManifest`.
  public var replayRatio: Double = 0.1
  /// Whether to 6-bit palettize the CoreML encoder to match stock ANE footprint.
  public var quantizeEncoder: Bool = true
  /// Evaluate baseline WER without fine-tuning or swapping models.
  public var evalOnly: Bool = false
  /// Skip the CoreML conversion and install after fine-tuning.
  public var skipSwap: Bool = false
  /// Remove the fine-tuned model, going back to the stock one, and exit.
  public var restore: Bool = false
  /// Print usage help and exit.
  public var showHelp: Bool = false

  public init() {}

  /// The dictation files under `dataDir`.
  public var paths: DictationPaths {
    return DictationPaths(dataDir: dataDir)
  }

  /// Directory the clips of the corrected dictations are exported to for training.
  public var clipsDir: String {
    return (manifestsDir as NSString).appendingPathComponent("clips")
  }

  /// Directory for prepared `train_manifest.jsonl` and `val_manifest.jsonl`.
  public var manifestsDir: String {
    return (dataDir as NSString).appendingPathComponent("manifests")
  }

  /// Directory for fine-tuning checkpoints and the exported `.nemo` archive.
  public var outputDir: String {
    return (dataDir as NSString).appendingPathComponent("outputs/accent-v1")
  }

  /// Path to the exported fine-tuned `.nemo` checkpoint.
  public var nemoOutputPath: String {
    return (outputDir as NSString).appendingPathComponent("parakeet-tdt-0.6b-v3-accent.nemo")
  }

  /// Directory for cached `FluidInference/mobius` sources and CoreML build artifacts.
  public var cacheDir: String {
    return (dataDir as NSString).appendingPathComponent("cache")
  }
}

/// Pure manifest parsing, filtering, splitting, and serialization for `nailgun dictation fine-tune`.
public enum DictationManifest {
  public struct Split: Equatable, Sendable {
    public var train: [DictationEntry]
    public var validation: [DictationEntry]
  }

  public enum Failure: Error, Equatable, CustomStringConvertible {
    case invalidJSON(line: Int, message: String)
    case tooFewClips(found: Int)

    public var description: String {
      switch self {
      case .invalidJSON(let line, let message):
        return "Invalid manifest JSON on line \(line): \(message)"
      case .tooFewClips(let found):
        return "Need at least 2 valid clips to split train/validation; found \(found)."
      }
    }
  }

  /// Decodes NeMo JSONL manifest lines into entries, skipping blank lines.
  public static func parse(_ content: String) throws -> [DictationEntry] {
    let decoder = JSONDecoder()
    var entries: [DictationEntry] = []
    for (index, rawLine) in content.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty {
        continue
      }
      do {
        var entry = try decoder.decode(DictationEntry.self, from: Data(trimmed.utf8))
        entry.text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        entries.append(entry)
      } catch {
        throw Failure.invalidJSON(line: index + 1, message: "\(error)")
      }
    }
    return entries
  }

  /// Encodes entries as NeMo-compatible JSONL with rounded durations and a trailing newline.
  public static func encode(_ entries: [DictationEntry]) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var lines: [String] = []
    for entry in entries {
      let rounded = DictationEntry(
        audioFilepath: entry.audioFilepath,
        duration: (entry.duration * 1000).rounded() / 1000,
        text: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
      let data = try encoder.encode(rounded)
      lines.append(String(decoding: data, as: UTF8.self))
    }
    return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
  }

  /// Filters entries by non-empty text and duration bounds, deterministically shuffles with `seed`, splits into
  /// train/validation, and optionally mixes `replay` entries into train only.
  public static func split(
    _ entries: [DictationEntry],
    valRatio: Double = 0.1,
    minDuration: Double = 0.5,
    maxDuration: Double = 15.0,
    seed: UInt64 = 42,
    replay: [DictationEntry] = [],
    replayRatio: Double = 0.1
  ) throws -> Split {
    var valid = entries.filter { entry in
      !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && entry.duration >= minDuration
        && entry.duration <= maxDuration
    }
    if valid.count < 2 {
      throw Failure.tooFewClips(found: valid.count)
    }

    var rng = SplitRNG(seed: seed)
    shuffle(&valid, using: &rng)

    let valCount = max(1, min(valid.count - 1, Int((Double(valid.count) * valRatio).rounded())))
    let validation = Array(valid.prefix(valCount))
    var train = Array(valid.dropFirst(valCount))

    if !replay.isEmpty && replayRatio > 0 {
      var replayPool = replay
      shuffle(&replayPool, using: &rng)
      let targetReplay = max(1, Int((Double(train.count) * replayRatio).rounded()))
      train.append(contentsOf: replayPool.prefix(targetReplay))
      shuffle(&train, using: &rng)
    }

    return Split(train: train, validation: validation)
  }

  private static func shuffle<T>(_ array: inout [T], using rng: inout SplitRNG) {
    guard array.count > 1 else {
      return
    }
    for i in stride(from: array.count - 1, through: 1, by: -1) {
      let j = Int(rng.next() % UInt64(i + 1))
      array.swapAt(i, j)
    }
  }

  private struct SplitRNG {
    var state: UInt64

    init(seed: UInt64) {
      self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> UInt64 {
      state ^= state << 13
      state ^= state >> 7
      state ^= state << 17
      return state
    }
  }
}

/// Argument parser and usage text for `nailgun dictation`.
public enum DictationCLI {
  public static let usage = """
    Usage: nailgun dictation fine-tune [options]

    Fine-tune NVIDIA Parakeet TDT 0.6B v3 on personal speech recordings, convert to
    FluidAudio CoreML, and install it as the model of nailgun's dictation. The clips are the
    dictations whose text was saved from the ⇥ editor, edited or confirmed, or corrected with
    `dictation.correctLast` (Correct Last Dictation… in the menu bar, the latest one keeping its clip); the
    recall of the anchor words of `snippets.vocabulary.words` in nailgun.yaml is reported.

    Subcommands:
      fine-tune (train)          Fine-tune the local dictation model and install it
      list (ls)                  List the dictations and training data, and their size, see `list --help`

    Options:
      --data-dir <dir>           Dataset and output root (default: ~/.local/share/nailgun/dictation)
      --epochs <n>               Number of fine-tuning epochs (default: 20 on CUDA, 5 on CPU)
      --batch-size <n>           Training batch size (default: 8 on CUDA, 2 on CPU)
      --lr <rate>                AdamW learning rate (default: 3e-5)
      --val-ratio <fraction>     Validation split ratio (default: 0.1)
      --replay-manifest <path>   Optional general-English JSONL mixed into train split only
      --replay-ratio <fraction>  Fraction of replay clips to mix in (default: 0.1)
      --no-quantize              Keep FP16 CoreML encoder instead of 6-bit palettization
      --eval-only                Evaluate baseline WER on the validation split and exit
      --skip-swap                Export the .nemo checkpoint without CoreML conversion or install
      --restore                  Remove the fine-tuned model, going back to the stock one
      --help                     Show this help
    """

  public enum Failure: Error, Equatable, CustomStringConvertible {
    case unknownSubcommand(String)
    case unknownOption(String)
    case missingValue(String)
    case invalidValue(option: String, value: String)

    public var description: String {
      switch self {
      case .unknownSubcommand(let name):
        return "Unknown dictation subcommand: \(name)"
      case .unknownOption(let option):
        return "Unknown option: \(option)"
      case .missingValue(let option):
        return "\(option) requires a value"
      case .invalidValue(let option, let value):
        return "Invalid value for \(option): \(value)"
      }
    }
  }

  /// Parses `arguments` following `nailgun dictation`.
  public static func parse(_ arguments: [String]) throws -> DictationFineTuneOptions {
    var options = DictationFineTuneOptions()
    guard let first = arguments.first else {
      options.showHelp = true
      return options
    }
    if first == "help" || first == "--help" || first == "-h" {
      options.showHelp = true
      return options
    }
    guard first == "fine-tune" || first == "train" else {
      throw Failure.unknownSubcommand(first)
    }

    var index = 1
    while index < arguments.count {
      let arg = arguments[index]
      switch arg {
      case "--help", "-h", "help":
        options.showHelp = true
        return options
      case "--no-quantize":
        options.quantizeEncoder = false
        index += 1
      case "--eval-only":
        options.evalOnly = true
        index += 1
      case "--skip-swap":
        options.skipSwap = true
        index += 1
      case "--restore":
        options.restore = true
        index += 1
      case "--data-dir", "--epochs", "--batch-size", "--lr", "--val-ratio", "--min-duration", "--max-duration",
        "--seed", "--replay-manifest", "--replay-ratio":
        guard index + 1 < arguments.count else {
          throw Failure.missingValue(arg)
        }
        let raw = arguments[index + 1]
        index += 2
        switch arg {
        case "--data-dir":
          options.dataDir = Paths.expand(raw)
        case "--epochs":
          guard let value = Int(raw), value > 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.epochs = value
        case "--batch-size":
          guard let value = Int(raw), value > 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.batchSize = value
        case "--lr":
          guard let value = Double(raw), value > 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.learningRate = value
        case "--val-ratio":
          guard let value = Double(raw), value > 0, value < 1 else {
            throw Failure.invalidValue(option: arg, value: raw)
          }
          options.valRatio = value
        case "--min-duration":
          guard let value = Double(raw), value >= 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.minDuration = value
        case "--max-duration":
          guard let value = Double(raw), value > 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.maxDuration = value
        case "--seed":
          guard let value = UInt64(raw) else { throw Failure.invalidValue(option: arg, value: raw) }
          options.seed = value
        case "--replay-manifest":
          options.replayManifest = Paths.expand(raw)
        case "--replay-ratio":
          guard let value = Double(raw), value >= 0 else { throw Failure.invalidValue(option: arg, value: raw) }
          options.replayRatio = value
        default:
          break
        }
      default:
        throw Failure.unknownOption(arg)
      }
    }
    return options
  }
}
