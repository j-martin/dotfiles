import Foundation

/// Parsing of the legacy `text<TAB>trigger<TAB>description` snippet lines, to convert them to YAML.
/// Backslashes, tabs and newlines in a field are written as `\\`, `\t` and `\n`.
public enum TsvSnippets {
  /// Returns `field` with its `\\`, `\t`, `\n` and `\r` escapes replaced, an unknown escape is kept as is.
  public static func unescape(_ field: String) -> String {
    var result = ""
    var escaping = false
    for character in field {
      if escaping {
        switch character {
        case "\\": result.append("\\")
        case "t": result.append("\t")
        case "n": result.append("\n")
        case "r": result.append("\r")
        default:
          result.append("\\")
          result.append(character)
        }
        escaping = false
      } else if character == "\\" {
        escaping = true
      } else {
        result.append(character)
      }
    }
    if escaping {
      result.append("\\")
    }
    return result
  }

  /// Returns `field` unescaped, nil when empty.
  static func optional(_ field: String?) -> String? {
    guard let field, !field.isEmpty else {
      return nil
    }
    return unescape(field)
  }

  /// Returns the snippets of the TSV `content`, skipping blank lines, and a message per invalid line.
  public static func parse(_ content: String, source: String) -> ([Snippet], [String]) {
    var snippets: [Snippet] = []
    var errors: [String] = []
    let lines = content.replacingOccurrences(of: "\r\n", with: "\n").split(
      separator: "\n", omittingEmptySubsequences: false)
    for (index, line) in lines.enumerated() where line.contains(where: { !SnippetMatcher.isSpace($0) }) {
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard let text = optional(fields.first) else {
        errors.append("\(source):\(index + 1): snippet has no text")
        continue
      }
      if fields.count > 3 {
        errors.append("\(source):\(index + 1): expected at most 3 tab separated fields")
        continue
      }
      snippets.append(
        Snippet(
          trigger: optional(fields.count > 1 ? fields[1] : nil), text: text,
          description: optional(fields.count > 2 ? fields[2] : nil)))
    }
    return (snippets, errors)
  }
}
