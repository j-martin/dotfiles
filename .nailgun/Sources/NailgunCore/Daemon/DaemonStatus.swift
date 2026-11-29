import Foundation

/// What the menu bar shows about the daemon.
public struct DaemonStatus: Equatable, Sendable {
  public var snippetCount: Int = 0
  /// Invalid snippet messages of the last reload.
  public var errors: [String] = []
  public var reloadedAt: Date? = nil
  public var expansionPaused = false
  public var clipboardPaused = false

  public init(
    snippetCount: Int = 0, errors: [String] = [], reloadedAt: Date? = nil, expansionPaused: Bool = false,
    clipboardPaused: Bool = false
  ) {
    self.snippetCount = snippetCount
    self.errors = errors
    self.reloadedAt = reloadedAt
    self.expansionPaused = expansionPaused
    self.clipboardPaused = clipboardPaused
  }

  /// SF Symbol of the menu bar icon: a warning on errors, then a pause sign when anything is paused.
  public var symbolName: String {
    if !errors.isEmpty {
      return "exclamationmark.triangle"
    }
    if expansionPaused || clipboardPaused {
      return "pause.circle"
    }
    return "bolt"
  }

  /// First line of the menu, e.g. `1592 snippets · reloaded 12:05`.
  public func summary(timeZone: TimeZone = .current) -> String {
    var parts = ["\(snippetCount) snippets"]
    if !errors.isEmpty {
      parts.append(errors.count == 1 ? "1 error" : "\(errors.count) errors")
    }
    if let reloadedAt {
      let formatter = DateFormatter()
      formatter.dateFormat = "HH:mm"
      formatter.timeZone = timeZone
      parts.append("reloaded " + formatter.string(from: reloadedAt))
    }
    return parts.joined(separator: " · ")
  }

  /// Returns `text` on one line with its whitespace runs collapsed, cut after `limit` characters, for a menu item.
  public static func menuTitle(_ text: String, limit: Int = 50) -> String {
    let line = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    return line.count > limit ? String(line.prefix(limit)) + "…" : line
  }
}
