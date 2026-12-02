import Foundation

/// The text typed since the cursor last moved, to find the triggers it ends with.
public struct TypingBuffer: Sendable {
  /// Virtual key codes of the delete key.
  public static let deleteKeyCode: Int64 = 51

  /// Virtual key codes moving the cursor or leaving the text: return, enter, escape, tab, arrows, home, end and pages.
  public static let resetKeyCodes: Set<Int64> = [36, 76, 53, 48, 123, 124, 125, 126, 115, 119, 116, 121]

  public private(set) var text = ""

  public init() {}

  /// Forgets the typed text, e.g. on a click.
  public mutating func reset() {
    text = ""
  }

  /// Updates the text with a key press, and returns the snippets whose trigger it now ends with, several for a
  /// duplicate trigger, forgetting the text.
  /// Keys with command, control, option or fn, and keys moving the cursor reset the text.
  public mutating func type(
    keyCode: Int64, characters: String, hasModifiers: Bool, library: SnippetLibrary, vim: Bool
  ) -> (snippets: [Snippet], trigger: String)? {
    if hasModifiers || Self.resetKeyCodes.contains(keyCode) {
      text = ""
      return nil
    }
    if keyCode == Self.deleteKeyCode {
      text = SnippetMatcher.pop(text)
      return nil
    }
    if characters.isEmpty {
      return nil
    }
    text = SnippetMatcher.push(text, characters, maxLength: library.bufferLength)
    guard let match = SnippetMatcher.findMatches(text, in: library.snippets, vim: vim) else {
      return nil
    }
    text = ""
    return match
  }
}
