import Foundation

/// The notes `space note` puts on Herdr terminals' labels (`jm.note.pane`, `jm.note.tab`, `jm.note.space`), as
/// `space note --pick` lists them to delete several at once.
public enum HerdrNotes {
  /// The scopes a note can be on, in the order they are listed.
  public static let scopes = ["pane", "tab", "space"]

  /// A note on a terminal's label.
  public struct Entry: Equatable, Sendable {
    /// `pane`, `tab` or `space`.
    public var scope: String
    /// The terminal whose label holds it.
    public var terminal: String
    /// Where it is, e.g. `dotfiles › review › claude`.
    public var place: String
    public var note: String
    /// When it was put, nil when its label does not say.
    public var at: Date?

    /// The label holding the note.
    public var label: String { "jm.note.\(scope)" }
    /// The label holding when it was put.
    public var timeLabel: String { "\(label).at" }

    public init(scope: String, terminal: String, place: String, note: String, at: Date? = nil) {
      self.scope = scope
      self.terminal = terminal
      self.place = place
      self.note = note
      self.at = at
    }
  }

  /// Returns the notes of `labels` (by terminal address), placed in `layout`'s spaces and tabs of this machine, a
  /// terminal no tab shows by its nearest ancestor `parents` gives; listed space by space and tab by tab as `layout`
  /// orders them, then the unplaced ones, pane, tab then space notes for each terminal.
  public static func entries(labels: [String: [String: String]], parents: [String: String], layout: HerdrWindow?)
    -> [Entry]
  {
    var places: [String: (order: Int, space: String, tab: String, app: String?)] = [:]
    var order = 0
    for space in layout?.spaces ?? [] where space.machine == nil {
      for tab in space.tabs {
        for shown in tab.terminals {
          places[shown.terminal] = (order, space.name, tab.name, shown.app)
          order += 1
        }
      }
    }
    let dates = ISO8601DateFormatter()
    var found: [(order: Int, scope: Int, entry: Entry)] = []
    for (terminal, values) in labels {
      let shown = layout?.shownTerminal(of: terminal, parents: parents) ?? terminal
      let place = places[shown]
      for scope in scopes {
        let note = values["jm.note.\(scope)"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !note.isEmpty else {
          continue
        }
        let parts: [String?]
        switch scope {
        case "space": parts = [place?.space]
        case "tab": parts = [place?.space, place?.tab]
        default: parts = [place?.space, place?.tab, place?.app ?? terminal]
        }
        let named = parts.compactMap { $0 }
        let entry = Entry(
          scope: scope, terminal: terminal, place: named.isEmpty ? terminal : named.joined(separator: " › "),
          note: note, at: values["jm.note.\(scope).at"].flatMap { dates.date(from: $0) })
        found.append((place?.order ?? Int.max, scopes.firstIndex(of: scope) ?? 0, entry))
      }
    }
    return found.sorted {
      ($0.order, $0.entry.terminal, $0.scope) < ($1.order, $1.entry.terminal, $1.scope)
    }.map(\.entry)
  }

  /// The line of `entry` in a picker: its scope, where it is and its note on one line.
  public static func line(_ entry: Entry) -> String {
    let note = entry.note.split(whereSeparator: \.isNewline).joined(separator: " ⏎ ")
    return "\(entry.scope.capitalized)  \(entry.place):  \(note)"
  }
}
