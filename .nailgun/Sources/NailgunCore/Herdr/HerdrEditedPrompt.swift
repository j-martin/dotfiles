import Foundation

/// A prompt edited in Emacs before it is sent to an agent, see `herdr.sendFileReference`'s "Edit in Emacs, then send".
public enum HerdrEditedPrompt {
  /// Returns the name of the file the prompt for the agent at `address` is edited in, a Markdown file so Emacs opens it
  /// in its Markdown mode: `nailgun-prompt-w3-20261209-143000.md`.
  public static func fileName(address: String, date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let safe = String(address.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    return "nailgun-prompt-\(safe)-\(formatter.string(from: date)).md"
  }

  /// Returns the prompt the edited file holds, its surrounding blank lines and trailing spaces dropped, nil when
  /// emptied.
  public static func prompt(_ text: String) -> String? {
    let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return prompt.isEmpty ? nil : prompt
  }
}
