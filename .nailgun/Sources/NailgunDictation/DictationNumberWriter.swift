import FluidAudio
import NailgunCore
import NailgunKit

/// Writes the numbers of a transcript as `DictationNumbers` says, with FluidAudio's NeMo text normalization (English):
/// inverse normalization for digits, normalization for words.
enum DictationNumberWriter {
  /// Returns `text` with its numbers written as `numbers` says, unchanged as heard.
  static func write(_ text: String, as numbers: DictationNumbers) -> String {
    switch numbers {
    case .heard: return text
    case .digits: return TextNormalizer.shared.normalizeSentence(text)
    case .words: return TextNormalizer.shared.tnNormalizeSentence(text)
    }
  }

  /// Whether the NeMo library is linked, else `write` changes nothing.
  static var isAvailable: Bool { TextNormalizer.shared.isNativeAvailable }
}
