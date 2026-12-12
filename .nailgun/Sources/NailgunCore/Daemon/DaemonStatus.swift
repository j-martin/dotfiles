import Foundation

/// What the menu bar shows about the daemon.
public struct DaemonStatus: Equatable, Sendable {
  public var snippetCount: Int = 0
  /// Invalid snippet messages of the last reload.
  public var errors: [String] = []
  public var reloadedAt: Date? = nil
  public var expansionPaused = false
  public var clipboardPaused = false
  public var startedAt: Date? = nil
  /// The app holding Secure Input, nil when it is off.
  public var secureInputHolder: String? = nil

  public init(
    snippetCount: Int = 0, errors: [String] = [], reloadedAt: Date? = nil, expansionPaused: Bool = false,
    clipboardPaused: Bool = false, startedAt: Date? = nil
  ) {
    self.snippetCount = snippetCount
    self.errors = errors
    self.reloadedAt = reloadedAt
    self.expansionPaused = expansionPaused
    self.clipboardPaused = clipboardPaused
    self.startedAt = startedAt
  }

  /// SF Symbol of the menu bar icon: a warning on errors, then a lock while an app holds Secure Input, then a pause
  /// sign when anything is paused.
  public var symbolName: String {
    if !errors.isEmpty {
      return "exclamationmark.triangle"
    }
    if secureInputHolder != nil {
      return "lock"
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
    if let secureInputHolder {
      parts.append("Secure Input held by \(secureInputHolder)")
    }
    if let reloadedAt {
      let formatter = DateFormatter()
      formatter.dateFormat = "HH:mm"
      formatter.timeZone = timeZone
      parts.append("reloaded " + formatter.string(from: reloadedAt))
    }
    return parts.joined(separator: " · ")
  }

  /// Top line of the menu saying when the daemon started, e.g. `Started 09:12`, or `Started Dec 4, 09:12` when not
  /// on the day of `now`.
  public func started(now: Date = Date(), timeZone: TimeZone = .current) -> String? {
    guard let startedAt else {
      return nil
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = calendar.isDate(startedAt, inSameDayAs: now) ? "HH:mm" : "MMM d, HH:mm"
    return "Started " + formatter.string(from: startedAt)
  }

  /// Returns `text` on one line with its whitespace runs collapsed, cut after `limit` characters, for a menu item.
  public static func menuTitle(_ text: String, limit: Int = 50) -> String {
    let line = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    return line.count > limit ? String(line.prefix(limit)) + "…" : line
  }
}
