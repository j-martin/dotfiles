import Foundation

/// Whether a clip holds speech, from the voice probabilities of its chunks (Silero VAD, 256 ms each): the model
/// sometimes makes up a word from the noise of a clip where nothing was said, dropped when no chunk sounds like a voice.
public enum DictationSpeech {
  /// The voice probability a chunk must reach by default, Silero's usual threshold.
  public static let defaultThreshold: Float = 0.5

  /// Returns whether one of the chunks of `probabilities` reaches `threshold`; always true when `threshold` is 0 or
  /// less (the check off) or there are no chunks to tell.
  public static func heard(_ probabilities: [Float], threshold: Float) -> Bool {
    guard threshold > 0, !probabilities.isEmpty else {
      return true
    }
    return probabilities.contains { $0 >= threshold }
  }
}
