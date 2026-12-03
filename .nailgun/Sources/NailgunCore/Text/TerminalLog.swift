import Foundation

/// Turns text copied from a terminal into a Markdown code block, without a language,, its shell prompts as `$ `.
public enum TerminalLog {
  /// Bundle identifiers of the terminal apps.
  public static let apps: Set<String> = [
    "dev.herdr.app", "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
    "com.github.wez.wezterm", "org.alacritty", "io.alacritty",
  ]

  /// Prompts replaced by `$ `: oh-my-zsh's robbyrussell (`➜  folder git:(main) ✗ `), bash's `user@host:folder$ `, and
  /// prompts ending with `❯`.
  private static let prompts = [
    #"^\s*➜\s+\S+\s+(git:\([^)]*\)\s+)?(✗\s+)?"#,
    #"^[\w.-]+@[\w.-]+:\S*\s?[$#]\s"#,
    #"^\S*\s?❯\s"#,
  ]

  /// Whether the clip was copied from a terminal app.
  public static func isTerminal(_ entry: ClipboardEntry) -> Bool {
    return entry.isText && !entry.redacted && entry.app.map(apps.contains) == true
  }

  /// Returns `text` as a ``` code block, each prompt as `$ `, trailing spaces and the blank or bare prompt lines at
  /// its ends dropped, nil when nothing is left. The fence is longer than the backtick runs of the text.
  public static func markdown(_ text: String) -> String? {
    var lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(
      separator: "\n", omittingEmptySubsequences: false
    )
    .map { replacingPrompt(String($0)).replacing(#/\s+$/#, with: "") }
    while let last = lines.last, last.isEmpty || last == "$" {
      lines.removeLast()
    }
    while let first = lines.first, first.isEmpty || first == "$" {
      lines.removeFirst()
    }
    guard !lines.isEmpty else {
      return nil
    }
    let body = lines.joined(separator: "\n")
    let longest = body.matches(of: #/`+/#).map { $0.output.count }.max() ?? 0
    let fence = String(repeating: "`", count: max(3, longest + 1))
    return fence + "\n" + body + "\n" + fence
  }

  /// Returns `line` with its prompt as `$ `, unchanged without one.
  private static func replacingPrompt(_ line: String) -> String {
    for prompt in prompts {
      if let regex = try? Regex(prompt), let match = line.prefixMatch(of: regex) {
        return "$ " + line[match.range.upperBound...]
      }
    }
    return line
  }

  /// Characters a line can fall short of the widest one and still be taken as wrapped: terminals and agents wrap at
  /// word boundaries.
  private static let wrapSlack = 12
  /// Narrowest width taken as a terminal's.
  private static let minWrapWidth = 40

  /// Returns `text` with the lines the terminal hard-wrapped joined back, nil when none was: a line about as wide as
  /// the widest, followed by a line that is neither empty nor a list item, is joined to it with a space, the indent of
  /// the next line dropped.
  public static func unwrapped(_ text: String) -> String? {
    var lines = text.components(separatedBy: "\n").map { line in
      String(line.reversed().drop { $0 == " " }.reversed())
    }
    let width = lines.map(\.count).max() ?? 0
    guard lines.count > 1, width >= minWrapWidth else {
      return nil
    }
    var joined = false
    var index = 0
    while index + 1 < lines.count {
      let next = lines[index + 1].trimmingCharacters(in: .whitespaces)
      let startsItem = next.wholeMatch(of: /([-*•>$]|\d+[.)])\s.*/) != nil
      if lines[index].count >= width - wrapSlack, !next.isEmpty, !startsItem {
        lines[index] += " " + next
        lines.remove(at: index + 1)
        joined = true
      } else {
        index += 1
      }
    }
    return joined ? lines.joined(separator: "\n") : nil
  }
}
