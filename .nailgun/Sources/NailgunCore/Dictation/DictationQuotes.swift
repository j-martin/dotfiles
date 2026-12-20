import Foundation

/// The spoken quotes of a transcript: "quote unquote age" writes `"age"`, and "quote the whole thing unquote" (or
/// "end quote", "close quote") writes `"the whole thing"`, the model's commas around the spoken words dropped.
public enum DictationQuotes {
  private static let separators = #"[\s,]*"#
  private static let closing = #"(?:unquote|end\s+quote|close\s+quote)"#

  /// Returns `text` with its spoken quotes written.
  public static func apply(_ text: String) -> String {
    var result = replace(
      #"\bquote\#(separators)unquote\#(separators)([\p{L}\p{N}][\p{L}\p{N}'’-]*)"#, in: text, with: "\"$1\"")
    result = replace(
      #"\bquote\#(separators)((?:(?!\bquote\b)[^.!?])+?)\#(separators)\b\#(closing)\b"#, in: result, with: "\"$1\"")
    return result
  }

  private static func replace(_ pattern: String, in text: String, with template: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
      return text
    }
    return regex.stringByReplacingMatches(
      in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
  }
}
