import Foundation

/// The `#words` of a reminder's text, made into Reminders tags by the `Nailgun Tags` shortcut.
public enum Hashtags {
  /// Returns the tags written as `#word` in `text`, in order, each once: letters, digits, `_` and `-`, not only digits
  /// (`#123` is an issue), not inside a word or URL (`a#b`, `page#anchor`).
  public static func tags(in text: String) -> [String] {
    let pattern = #"(?<![\p{L}\p{N}_#/&])#([\p{L}\p{N}_-]+)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
      return []
    }
    var tags: [String] = []
    for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
      guard let range = Range(match.range(at: 1), in: text) else {
        continue
      }
      let tag = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
      if !tag.isEmpty, !tag.allSatisfy(\.isNumber), !tags.contains(tag) {
        tags.append(tag)
      }
    }
    return tags
  }
}
