import Foundation

/// Pure parts of the "add a reminder" prompt.
public enum ReminderPrompt {
  /// A row previewing the parsed title and due date.
  public struct Row: Equatable, Sendable {
    public var text: String
    public var subText: String
    /// True for the row creating the reminder without notes.
    public var noNote: Bool
  }

  /// Returns `date` as shown in the previews and alerts, e.g. `Tue Oct 27 06:30`.
  public static func format(_ date: Date, calendar: Calendar = .current) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "EEE MMM dd HH:mm"
    return formatter.string(from: date)
  }

  /// Returns the initial text of the reminder prompt: empty when `empty` (e.g. a dotfiles todo), else `oneLine`
  /// (selection or clipboard) when non-empty, else `contextTitle`.
  public static func initialQuery(oneLine: String, contextTitle: String?, empty: Bool) -> String {
    if empty {
      return ""
    }
    return oneLine.isEmpty ? (contextTitle ?? "") : oneLine
  }

  /// Returns the rows previewing `query`: with notes, and a second one without when there would be notes.
  public static func preview(query: String, contextTitle: String?, hasNotes: Bool, now: Date = Date()) -> [Row] {
    let parsed = NlpDate.parse(query, now: now)
    let text = parsed.title.isEmpty ? "New reminder" : parsed.title
    let dueText = parsed.due.map { "⏰ " + format($0) } ?? "No due date"
    var subText = dueText
    if let contextTitle {
      subText += "   🔗 " + contextTitle
    }
    var rows = [Row(text: text, subText: subText, noNote: false)]
    if hasNotes {
      rows.append(Row(text: text, subText: dueText + "   🚫 No note", noNote: true))
    }
    return rows
  }

  /// Returns the title, link and details of a window, one per line.
  public static func describe(title: String, url: String?, details: [String]) -> String {
    return ([title] + (url.map { [$0] } ?? []) + details).joined(separator: "\n")
  }

  /// Returns the notes of the reminder titled `title`: the selection `raw` unless it is the title, then the `context`
  /// of the window, nil without any. `oneLine` is `raw` on one line.
  public static func notes(raw: String, oneLine: String, title: String, context: String?) -> String? {
    var parts: [String] = []
    if !raw.isEmpty && SlackText.replace(#"\s+"#, in: title, with: " ") != oneLine {
      parts.append(raw)
    }
    if let context {
      parts.append(context)
    }
    return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
  }

  /// Returns the notes of the reminder typed as `text` and titled `title`: the lines typed after the first, then,
  /// unless `noNote`, the selection `raw` unless it is the title and the window's `context`; nil without any.
  public static func notes(
    text: String, title: String, raw: String, oneLine: String, context: String?, noNote: Bool
  ) -> String? {
    let contextNotes = noNote ? nil : notes(raw: raw, oneLine: oneLine, title: title, context: context)
    return DotfilesTodo.splitTitleAndNotes(text, notes: contextNotes).notes
  }
}
