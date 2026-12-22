import Foundation

/// What Herdr shows of a space: its terminals (agents and shells), and the notes `space note` puts on its panes, tabs and
/// Herdr space, grouped as jm-spaces shows them: a space shows its own note, then its tabs' and their panes' (a note
/// bubbles up to what holds it); a repository, the notes of the panes in its directory, then of their tabs. A row shows the
/// first one's first words and "+N" for the others.
public struct SpaceHerdr: Sendable {
  /// A note and where it is, e.g. `Tab "review"`.
  public struct Block: Equatable, Sendable {
    public var label: String
    public var note: String
    public var at: Date?

    public init(label: String, note: String, at: Date? = nil) {
      self.label = label
      self.note = note
      self.at = at
    }
  }

  /// A Herdr terminal: its labels, its directory (as jm-spaces places it), its parent, its program (e.g. `claude`) and
  /// what that says it is doing (e.g. `working`).
  public struct Terminal: Equatable, Sendable {
    public var address: String
    public var labels: [String: String]
    public var directory: String?
    public var parent: String?
    public var agent: String?
    public var status: String?

    public init(
      address: String, labels: [String: String], directory: String? = nil, parent: String? = nil, agent: String? = nil,
      status: String? = nil
    ) {
      self.address = address
      self.labels = labels
      self.directory = directory
      self.parent = parent
      self.agent = agent
      self.status = status
    }
  }

  /// A terminal of a space and the tab showing it (its parent's for a sub-agent), nil when no tab does.
  public struct Member: Equatable, Sendable {
    public var terminal: Terminal
    public var tab: String?

    /// Its line, e.g. `claude (working) · tab "api"`.
    public var line: String {
      let name = terminal.agent ?? terminal.address
      let status = terminal.status.map { " (\($0))" } ?? ""
      let sub = shown ? "" : tab == nil ? " · in no pane" : " · sub-agent"
      return name + status + (tab.map { " · tab \"\($0)\"" } ?? "") + sub
    }

    /// Whether a pane shows it, false for a sub-agent.
    public var shown = true
  }

  /// How many words of a note show beside a name.
  public static let words = 4

  private let layout: HerdrWindow
  private let terminals: [String: Terminal]
  private let parents: [String: String]

  /// Returns the notes of `terminals` placed in `layout`.
  public init(layout: HerdrWindow, terminals: [Terminal]) {
    self.layout = layout
    self.terminals = Dictionary(terminals.map { ($0.address, $0) }) { first, _ in first }
    self.parents = self.terminals.compactMapValues(\.parent)
  }

  /// Returns the terminals of `space`: those its Herdr space shows, tab by tab, each followed by its sub-agents, then
  /// those labeled with the space that no tab shows.
  public func members(of space: Space) -> [Member] {
    var members: [Member] = []
    var seen: Set<String> = []
    for tab in herdrSpace(of: space)?.tabs ?? [] {
      for shown in tab.terminals {
        guard let terminal = terminals[shown.terminal], seen.insert(shown.terminal).inserted else {
          continue
        }
        members.append(Member(terminal: terminal, tab: tab.name))
        for address in terminals.keys.sorted() where under([shown.terminal], address) {
          if seen.insert(address).inserted, let child = terminals[address] {
            members.append(Member(terminal: child, tab: tab.name, shown: false))
          }
        }
      }
    }
    let labeled = terminals.values.filter { $0.labels["jm.space"] == space.path && !seen.contains($0.address) }
    return members + labeled.sorted { $0.address < $1.address }.map { Member(terminal: $0, tab: nil, shown: false) }
  }

  /// Returns the notes of `space`'s Herdr space: its own, then each tab's and its panes'.
  public func blocks(of space: Space) -> [Block] {
    guard let herdr = herdrSpace(of: space) else {
      return []
    }
    var blocks =
      note("space", in: herdr.tabs.flatMap(\.terminals).map(\.terminal)).map {
        [Block(label: "Space", note: $0.note, at: $0.at)]
      } ?? []
    for tab in herdr.tabs {
      blocks += tabBlocks(tab) + paneBlocks(tab.terminals, tab: tab)
    }
    return blocks
  }

  /// Returns the notes of the panes of `space`'s Herdr space in `directory` (a repository of the space), then of their tabs.
  public func blocks(of space: Space, directory: String) -> [Block] {
    guard let herdr = herdrSpace(of: space) else {
      return []
    }
    let inside = { (shown: HerdrWindow.Terminal) -> Bool in
      guard let path = terminals[shown.terminal]?.directory else {
        return false
      }
      return path == directory || path.hasPrefix(directory + "/")
    }
    let tabs = herdr.tabs.filter { $0.terminals.contains(where: inside) }
    return tabs.flatMap { paneBlocks($0.terminals.filter(inside), tab: $0) } + tabs.flatMap(tabBlocks)
  }

  /// Returns what shows beside a name: the first note's first words, "…" when it has more, and "+N" for the others;
  /// "" without notes.
  public static func short(_ blocks: [Block]) -> String {
    guard let first = blocks.first else {
      return ""
    }
    let all = first.note.split(whereSeparator: \.isWhitespace)
    let line = (first.note.split(whereSeparator: \.isNewline).first ?? "").split(whereSeparator: \.isWhitespace)
    let shown = line.prefix(words).joined(separator: " ")
    let more = blocks.count > 1 ? " +\(blocks.count - 1)" : ""
    return (line.prefix(words).count < all.count ? shown + " …" : shown) + more
  }

  /// Returns every note of `blocks` with where it is and when it was last updated, a blank line between them.
  public static func text(_ blocks: [Block], now: Date = Date()) -> String {
    return blocks.map { block in
      let updated = block.at.map { "\nUpdated " + RelativeTime.ago($0, now: now) } ?? ""
      return "\(block.label): \(block.note)\(updated)"
    }.joined(separator: "\n\n")
  }

  private func herdrSpace(of space: Space) -> HerdrWindow.HerdrSpace? {
    let labeled = Set(terminals.values.filter { $0.labels["jm.space"] == space.path }.map(\.address))
    return layout.space(of: space, labeled: labeled)
  }

  private func tabBlocks(_ tab: HerdrWindow.Tab) -> [Block] {
    return note("tab", in: tab.terminals.map(\.terminal)).map {
      [Block(label: "Tab \"\(tab.name)\"", note: $0.note, at: $0.at)]
    } ?? []
  }

  private func paneBlocks(_ shown: [HerdrWindow.Terminal], tab: HerdrWindow.Tab) -> [Block] {
    return shown.compactMap { pane in
      note("pane", in: [pane.terminal], children: false).map {
        Block(label: "Pane \"\(pane.app ?? pane.terminal)\" of \"\(tab.name)\"", note: $0.note, at: $0.at)
      }
    }
  }

  /// Returns the `scope` notes of the `shown` terminals and, unless `children` is false, of the terminals no pane
  /// shows under them (sub-agents), joined with " · ", the latest time kept; nil without one.
  private func note(_ scope: String, in shown: [String], children: Bool = true) -> (note: String, at: Date?)? {
    let addresses = children ? shown + terminals.keys.sorted().filter { under(shown, $0) } : shown
    let dates = ISO8601DateFormatter()
    var notes: [String] = []
    var latest: Date?
    for address in addresses {
      let labels = terminals[address]?.labels ?? [:]
      let text = labels["jm.note.\(scope)"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !text.isEmpty, !notes.contains(text) else {
        continue
      }
      notes.append(text)
      if let at = labels["jm.note.\(scope).at"].flatMap({ dates.date(from: $0) }) {
        latest = max(latest ?? at, at)
      }
    }
    return notes.isEmpty ? nil : (notes.joined(separator: " · "), latest)
  }

  /// Whether `address` is a terminal no tab shows whose nearest shown ancestor is one of `shown`.
  private func under(_ shown: [String], _ address: String) -> Bool {
    guard !shown.contains(address), let ancestor = layout.shownTerminal(of: address, parents: parents),
      ancestor != address
    else {
      return false
    }
    return shown.contains(ancestor)
  }
}
