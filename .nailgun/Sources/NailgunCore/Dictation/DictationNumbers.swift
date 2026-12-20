import Foundation

/// How a dictation writes numbers, `dictation.numbers`: as the model heard them, as digits ("two hundred" -> 200), or
/// spelled out (200 -> "two hundred"); ⌥N goes through them while dictating.
public enum DictationNumbers: String, Decodable, Equatable, Sendable, CaseIterable {
  case heard
  case digits
  case words

  /// The next one, for ⌥N.
  public var next: DictationNumbers {
    switch self {
    case .heard: return .digits
    case .digits: return .words
    case .words: return .heard
    }
  }

  /// How the hint shows it.
  public var label: String {
    switch self {
    case .heard: return "as heard"
    case .digits: return "digits"
    case .words: return "words"
    }
  }

  public init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    guard let numbers = DictationNumbers(rawValue: text) else {
      throw DecodingError.dataCorrupted(
        DecodingError.Context(
          codingPath: decoder.codingPath,
          debugDescription: "dictation.numbers is heard, digits or words, not \(text)"))
    }
    self = numbers
  }
}
