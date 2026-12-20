import FluidAudio
import Foundation
import NailgunCore

/// Transcribes 16 kHz mono samples with Parakeet TDT v3 on the Neural Engine: the fine-tuned model of `modelDir` when
/// it is there, else the stock one, downloaded once to FluidAudio's cache. Calls back on the main queue.
final class DictationTranscriber {
  private var manager: AsrManager?
  /// Bumped on each load, so an older load finishing late is dropped.
  private var generation = 0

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
        DispatchQueue.main.async {
          guard current == self.generation else {
            return
          }
          self.manager = manager
          completion(.success(description))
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
    Task.detached(priority: .userInitiated) {
      do {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(padded, decoderState: &state)
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = (result.tokenTimings ?? []).map {
          DictationWords.Token(text: $0.token, start: $0.startTime, end: $0.endTime)
        }
        DispatchQueue.main.async { completion(.success((text, tokens))) }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }
}
