import Foundation

/// What `space herdr pane` tells of a Herdr terminal: where Herdr shows it, the space its `jm.space` label names, the
/// spaces holding its directory, what `space herdr arrange` would do with it, and where those disagree.
public struct PaneReport: Encodable, Equatable, Sendable {
  /// The terminal as `space herdr layout` shows it.
  public var pane: SpaceLayout.Pane
  /// The Herdr space showing it, nil when in no pane.
  public var herdrSpace: String?
  /// The machine of that Herdr space, nil on this one.
  public var machine: String?
  public var tab: String?
  /// The space whose Herdr space shows it, nil when an unmanaged Herdr space does, or none.
  public var shownIn: String?
  /// The space its `jm.space` label names.
  public var labeled: String?
  /// The directory telling which space it belongs to: a shell's live directory, another program's start directory.
  public var directory: String?
  /// The spaces holding `directory`, the deepest first.
  public var byDirectory: [String]
  /// What `space herdr arrange` would do with it.
  public var arrange: String
  /// Where the spaces above disagree, and what `space herdr arrange` would change, each a sentence; empty when they
  /// agree and it leaves the terminal where it is.
  public var mismatches: [String]

  public init(
    pane: SpaceLayout.Pane, herdrSpace: String?, machine: String?, tab: String?, shownIn: String?, labeled: String?,
    directory: String?, byDirectory: [String], arrange: String, arrangeChanges: Bool, names: [String: String],
    catchall: String
  ) {
    self.pane = pane
    self.herdrSpace = herdrSpace
    self.machine = machine
    self.tab = tab
    self.shownIn = shownIn
    self.labeled = labeled
    self.directory = directory
    self.byDirectory = byDirectory
    self.arrange = arrange
    mismatches = Self.mismatches(
      inPane: herdrSpace != nil, shownIn: shownIn, labeled: labeled, byDirectory: byDirectory, names: names,
      catchall: catchall)
    if arrangeChanges {
      mismatches.append("`space herdr arrange` " + arrange)
    }
  }

  /// Returns where the space Herdr shows the terminal in (`shownIn`), the one its label names (`labeled`) and the ones
  /// holding its directory (`byDirectory`) disagree, each space by its name in `names`. `catchall` holds terminals of any
  /// directory, so its directory is never held against it.
  public static func mismatches(
    inPane: Bool, shownIn: String?, labeled: String?, byDirectory: [String], names: [String: String], catchall: String
  ) -> [String] {
    let name = { (path: String) in names[path] ?? Paths.abbreviate(path) }
    let directorySpaces = byDirectory.map(name).joined(separator: ", ")
    var found: [String] = []
    if !inPane {
      found.append("Herdr shows it in no pane")
    } else if shownIn == nil {
      found.append("it is in a Herdr space no space has")
    }
    if let labeled, let shownIn, labeled != shownIn {
      found.append("labeled \(name(labeled)), but shown in the Herdr space of \(name(shownIn))")
    }
    let owner = labeled ?? shownIn
    if let owner, owner != catchall, !byDirectory.isEmpty, !byDirectory.contains(owner) {
      let by = labeled == nil ? "shown in" : "labeled"
      found.append("\(by) \(name(owner)), but its directory is in \(directorySpaces)")
    }
    if byDirectory.count > 1 {
      found.append("several spaces hold its directory: \(directorySpaces)")
    }
    return found
  }

  /// Returns `text` cut to `limit` characters, `…` ending it when cut.
  static func shortened(_ text: String, limit: Int = 160) -> String {
    return text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
  }

  /// Returns the report as `space herdr pane` prints it, one fact a line, then the mismatches, each marked ⚠️.
  public func lines(names: [String: String]) -> [String] {
    let name = { (path: String) in names[path] ?? Paths.abbreviate(path) }
    let what = [pane.app, pane.status].compactMap { $0 }.joined(separator: " ")
    var lines = [
      [pane.terminal, what, pane.name.map { "\"\($0)\"" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    ]
    func add(_ title: String, _ value: String?) {
      if let value, !value.isEmpty {
        lines.append("  " + title.padding(toLength: 14, withPad: " ", startingAt: 0) + value)
      }
    }
    let place = herdrSpace.map { (machine.map { $0 + ": " } ?? "") + $0 + (tab.map { " › " + $0 } ?? "") }
    add("Herdr", (place ?? "in no pane") + (pane.pane.map { " › pane " + $0 } ?? ""))
    add("Shown in", shownIn.map(name) ?? (herdrSpace == nil ? "-" : "an unmanaged Herdr space"))
    add("Label", labeled.map(name) ?? "none")
    add("Directory", directory.map { Paths.abbreviate($0) })
    if let start = pane.directory, start != directory {
      add("Started in", Paths.abbreviate(start))
    }
    if let live = pane.liveDirectory, live != directory {
      add("Now in", Paths.abbreviate(live))
    }
    add("By directory", byDirectory.isEmpty ? "no space" : byDirectory.map(name).joined(separator: ", "))
    add("Command", pane.command.map { Self.shortened($0.joined(separator: " ")) })
    add("Session", pane.labels["jm.session"])
    add("Parent", pane.parent)
    add("Sub-agents", pane.children.joined(separator: " "))
    let other = pane.labels.keys.filter { !["jm.space", "jm.session"].contains($0) }.sorted()
    add("Labels", other.map { "\($0)=\(pane.labels[$0] ?? "")" }.joined(separator: " "))
    add("Arrange", arrange)
    lines +=
      mismatches.isEmpty
      ? ["✅ its Herdr space, label and directory agree, and arrange leaves it"] : mismatches.map { "⚠️ " + $0 }
    return lines
  }
}
