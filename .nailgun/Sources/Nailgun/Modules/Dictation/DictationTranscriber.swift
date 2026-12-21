import FluidAudio
import Foundation
import NailgunCore
import NailgunKit

/// Transcribes 16 kHz mono samples with Parakeet TDT v3 on the Neural Engine: the fine-tuned model of `modelDir` when
/// it is there, else the stock one, downloaded once to FluidAudio's cache. A transcript of a clip where Silero VAD
/// hears no voice is dropped, see `DictationSpeech`. Calls back on the main queue.
final class DictationTranscriber {
  private var manager: AsrManager?
  private var vad: VadManager?
  /// The voice probability a chunk must reach for a transcript to be kept, 0 keeping them all.
  var speechThreshold = DictationSpeech.defaultThreshold
  /// Called with each transcript dropped for want of a voice.
  var onDropped: ((String) -> Void)?
  /// Bumped on each load, so an older load finishing late is dropped.
  private var generation = 0
  /// How long the last transcription took, set before its completion is called.
  private(set) var lastTimings = Timings()

  /// How long a transcription took, in seconds: waiting for the model (e.g. behind a preview), decoding, and the
  /// voice check, run alongside the decoding.
  struct Timings {
    var queued: Double = 0
    var decoding: Double = 0
    var voiceCheck: Double = 0
  }

  /// Whether a model is loaded.
  var isLoaded: Bool { manager != nil }

  /// Loads the model, biased toward `words` when decoding (e.g. tool names), then calls `completion` with what was
  /// loaded, or the error.
  func load(modelDir: String, words: [String], completion: @escaping (Result<String, Error>) -> Void) {
    generation += 1
    let current = generation
    let local = URL(fileURLWithPath: modelDir, isDirectory: true)
    Task.detached(priority: .utility) {
      do {
        let models: AsrModels
        let description: String
        if AsrModels.modelsExist(at: local, version: .v3) {
          models = try AsrModels.loadLocal(from: local, version: .v3)
          description = "fine-tuned model of \(modelDir)"
        } else {
          models = try await AsrModels.downloadAndLoad(version: .v3)
          description = "stock Parakeet TDT v3"
        }
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        await manager.setCustomVocabulary(words.map { CustomVocabularyTerm(text: $0) })
        var vad: VadManager?
        var vadFailure = ""
        do {
          vad = try await VadManager()
        } catch {
          vadFailure = ", without the check that something was said: \(error)"
        }
        DispatchQueue.main.async {
          guard current == self.generation else {
            return
          }
          self.manager = manager
          self.vad = vad
          completion(.success(description + vadFailure))
        }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  /// Biases the loaded model toward `words` from now on; the next `load` takes its own.
  func setWords(_ words: [String]) {
    guard let manager else {
      return
    }
    Task.detached(priority: .utility) {
      await manager.setCustomVocabulary(words.map { CustomVocabularyTerm(text: $0) })
    }
  }

  /// Transcribes `samples`, padded with silence to the shortest audio the model takes.
  func transcribe(_ samples: [Float], completion: @escaping (Result<String, Error>) -> Void) {
    transcribeTimed(samples) { result in completion(result.map(\.text)) }
  }

  /// Transcribes `samples` like `transcribe`, with when each token starts, e.g. to cut the clip before a word.
  func transcribeTimed(
    _ samples: [Float], completion: @escaping (Result<(text: String, tokens: [DictationWords.Token]), Error>) -> Void
  ) {
    guard let manager else {
      completion(
        .failure(
          NSError(
            domain: "nailgun.dictation", code: 2,
            userInfo: [NSLocalizedDescriptionKey: "The dictation model is not loaded yet"])))
      return
    }
    let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: Int(DictationRecorder.sampleRate))
    let padded = samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
    let vad = speechThreshold > 0 ? vad : nil
    let threshold = speechThreshold
    let onDropped = onDropped
    let submitted = Date()
    Task.detached(priority: .userInitiated) {
      do {
        async let speech = Self.voiceProbabilities(samples, vad: vad)
        var timings = Timings()
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let decoding = Date()
        timings.queued = decoding.timeIntervalSince(submitted)
        let result = try await manager.transcribe(padded, decoderState: &state)
        timings.decoding = Date().timeIntervalSince(decoding)
        var text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var tokens = (result.tokenTimings ?? []).map {
          DictationWords.Token(text: $0.token, start: $0.startTime, end: $0.endTime)
        }
        let (probabilities, voiceCheck) = await speech
        timings.voiceCheck = voiceCheck
        if !text.isEmpty, let probabilities, !DictationSpeech.heard(probabilities, threshold: threshold) {
          let dropped = text
          DispatchQueue.main.async { onDropped?(dropped) }
          text = ""
          tokens = []
        }
        DispatchQueue.main.async { [text, tokens, timings] in
          self.lastTimings = timings
          completion(.success((text, tokens)))
        }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  /// Returns the voice probability of each chunk of `samples`, nil without a check, with how long it took.
  private static func voiceProbabilities(_ samples: [Float], vad: VadManager?) async -> ([Float]?, Double) {
    guard let vad else {
      return (nil, 0)
    }
    let started = Date()
    let chunks = try? await vad.process(samples)
    return (chunks.map { $0.map(\.probability) }, Date().timeIntervalSince(started))
  }
}
