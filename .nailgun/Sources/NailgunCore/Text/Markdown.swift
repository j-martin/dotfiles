import Foundation

/// Markdown helpers.
public enum Markdown {
  /// Returns a link to `url`, escaping brackets and collapsing whitespace in `title`, and percent-encoding whitespace
  /// and closing parentheses in `url`: `A [b]`, `https://e.com/a b)` -> `[A \[b\]](https://e.com/a%20b%29)`.
  public static func link(title: String, url: String) -> String {
    let collapsed = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let leading = title.first?.isWhitespace == true ? " " : ""
    let trailing = title.last?.isWhitespace == true && !collapsed.isEmpty ? " " : ""
    let escapedTitle = (leading + collapsed + trailing).replacingOccurrences(of: "[", with: "\\[")
      .replacingOccurrences(of: "]", with: "\\]")
    var escapedURL = ""
    for character in url {
      if character.isWhitespace {
        escapedURL += "%20"
      } else if character == ")" {
        escapedURL += "%29"
      } else {
        escapedURL.append(character)
      }
    }
    return "[" + escapedTitle + "](" + escapedURL + ")"
  }

  /// Returns `text` as a fenced code block, its fence longer than its backtick runs, its trailing newlines dropped.
  public static func codeBlock(_ text: String) -> String {
    let body = text.trimmingCharacters(in: .newlines)
    let longest = body.matches(of: #/`+/#).map { $0.output.count }.max() ?? 0
    let fence = String(repeating: "`", count: max(3, longest + 1))
    return fence + "\n" + body + "\n" + fence
  }

  /// Returns the one line `text` as inline code, its backticks longer than its backtick runs and padded with a space
  /// when it starts or ends with one; nil when it spans several lines: `a`b` -> ``a`b``.
  public static func inlineCode(_ text: String) -> String? {
    let line = text.trimmingCharacters(in: .newlines)
    guard !line.isEmpty, !line.contains(where: \.isNewline) else {
      return nil
    }
    let longest = line.matches(of: #/`+/#).map { $0.output.count }.max() ?? 0
    let ticks = String(repeating: "`", count: longest + 1)
    let padding = line.hasPrefix("`") || line.hasSuffix("`") ? " " : ""
    return ticks + padding + line + padding + ticks
  }

  /// Returns `text` in a collapsible `<details>` block titled `summary`, its trailing newlines dropped.
  public static func details(_ text: String, summary: String = "Details") -> String {
    return "<details>\n<summary>\(summary)</summary>\n\n" + text.trimmingCharacters(in: .newlines)
      + "\n\n</details>"
  }

  /// Returns `text` as a quote, without its trailing newlines: `a\n\nb\n` -> `> a\n>\n> b`.
  public static func quote(_ text: String) -> String {
    return SnippetMatcher.markdownQuote(text)
  }
}
