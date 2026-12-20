import Foundation

/// The case of the first word of a dictation, which the model always capitalizes, having no idea of the text it goes
/// into: in a terminal or Emacs, or in the middle of a sentence, e.g. a commit message, it should not be.
public enum DictationCasing {
  /// Returns `text` with its first letter capitalized when `capitalize` is true, its first word lowercased when false
  /// (see `lowercasingFirstWord`), as it is when nil.
  public static func apply(_ text: String, capitalize: Bool?, keep: Set<String> = []) -> String {
    switch capitalize {
    case .some(true):
      return text.prefix(1).uppercased() + text.dropFirst()
    case .some(false):
      return lowercasingFirstWord(text, keep: keep)
    case .none:
      return text
    }
  }

  /// Returns `text` with its first letter cased as the first letter of `pasted`, e.g. a correction replacing what was
  /// pasted, which was cased for where it went.
  public static func matching(_ pasted: String, _ text: String) -> String {
    guard let letter = pasted.first(where: \.isLetter) else {
      return text
    }
    return apply(text, capitalize: letter.isUppercase ? true : (letter.isLowercase ? false : nil))
  }

  /// Returns whether a dictation going after `before`, the text before the cursor, starts a sentence: nothing but
  /// spaces before it, or a line, a `.`, `!` or `?` ending before it.
  public static func startsSentence(after before: String) -> Bool {
    let trimmed = before.replacingOccurrences(of: "[ \\t]+$", with: "", options: .regularExpression)
    guard let last = trimmed.last else {
      return true
    }
    return last.isNewline || ".!?".contains(last)
  }

  /// Returns `text` with its first word in lowercase, unless it is `I` or one of its contractions, has a capital after
  /// its first letter (`PR`, `GitHub`), or is one of `keep`, e.g. the vocabulary words, compared ignoring case.
  public static func lowercasingFirstWord(_ text: String, keep: Set<String> = []) -> String {
    let first = text.prefix { !$0.isWhitespace }
    let letters = String(first.filter(\.isLetter))
    let isI = letters == "I" || first.hasPrefix("I'") || first.hasPrefix("I’")
    let capitalInside = letters.dropFirst().contains { $0.isUppercase }
    let kept = keep.contains { $0.lowercased() == letters.lowercased() }
    guard !letters.isEmpty, !isI, !capitalInside, !kept else {
      return text
    }
    return text.prefix(1).lowercased() + text.dropFirst()
  }
}
