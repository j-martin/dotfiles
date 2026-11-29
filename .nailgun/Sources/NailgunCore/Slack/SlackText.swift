import Foundation

/// Text matching shared by the Slack and Reminders parsers.
public enum SlackText {
  /// Returns the capture groups of the first match of `pattern` in `text`, nil without a match. Unmatched groups are
  /// empty, and `.` matches newlines.
  public static func capture(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
      return nil
    }
    guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
      return nil
    }
    return (1..<match.numberOfRanges).map { index in
      Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
    }
  }

  /// Returns `text` with every match of `pattern` replaced by `template`.
  public static func replace(_ pattern: String, in text: String, with template: String = "") -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
      return text
    }
    return regex.stringByReplacingMatches(
      in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
  }
}
