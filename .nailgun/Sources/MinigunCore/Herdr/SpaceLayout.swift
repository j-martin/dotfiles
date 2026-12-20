import Foundation

/// What `space layout` shows: every space with its Herdr space, tabs and panes, each pane's terminal with its labels
/// (`jm.space`, `jm.note.*`, `jm.session`, ...), then the Herdr spaces no space has and the terminals in no pane.
public enum SpaceLayout {
  /// A terminal, shown in a pane or not.
  public struct Pane: Encodable, Equatable, Sendable {
    /// nil for a terminal in no pane.
    public var pane: String?
    public var terminal: String
    /// The agent or program Herdr shows, e.g. `claude-code`.
    public var app: String?
    public var name: String?
    public var state: String?
    /// The agent's status, e.g. `working` or `idle`.
    public var status: String?
    public var parent: String?
    /// The directory it started in.
    public var directory: String?
    /// The directory of its foreground program now, e.g. its shell's after a `cd`.
    public var liveDirectory: String?
    /// The command line of its foreground program.
    public var command: [String]?
    public var labels: [String: String]
    /// Its sub-agents' terminals, which Herdr shows in no pane of their own.
    public var children: [String]
  }

  public struct Tab: Encodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var panes: [Pane]
  }

  /// A Herdr space.
  public struct HerdrSpace: Encodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var directory: String?
    /// nil on this machine.
    public var machine: String?
    public var tabs: [Tab]
  }

  /// The Herdr side of the spaces.
  public struct Herdr: Equatable, Sendable {
    /// The Herdr space of each space, by space path.
    public var bySpace: [String: HerdrSpace]
    /// The Herdr spaces no space has, those of the other machines included.
    public var unmanaged: [HerdrSpace]
    /// The live terminals in no pane, sub-agents excepted (listed under their parent).
    public var paneless: [Pane]
  }

  /// Returns the Herdr spaces of `window` matched to `spaces` (`HerdrWindow.space(of:labeled:)`), the others, and the
  /// terminals in no pane, each pane with what `terminals` says of its terminal.
  public static func make(spaces: [Space], window: HerdrWindow, terminals: [HcCoreTerminal]) -> Herdr {
    let byAddress = Dictionary(terminals.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
    let children = Dictionary(grouping: terminals.filter { $0.parent != nil }, by: { $0.parent ?? "" })
      .mapValues { $0.map(\.address).sorted() }
    let pane = { (address: String, shown: HerdrWindow.Terminal?) -> Pane in
      let found = byAddress[address]
      return Pane(
        pane: shown?.pane, terminal: address, app: shown?.app ?? found?.status?.app,
        name: found?.details.name, state: found?.state, status: found?.status?.state, parent: found?.parent,
        directory: found?.details.cwd, liveDirectory: found?.details.foreground?.cwd,
        command: found?.details.foreground?.argv,
        labels: found?.details.labels ?? [:], children: children[address] ?? [])
    }
    let view = { (herdr: HerdrWindow.HerdrSpace) -> HerdrSpace in
      HerdrSpace(
        id: herdr.id, name: herdr.name, directory: herdr.directory, machine: herdr.machine,
        tabs: herdr.tabs.map { tab in
          Tab(id: tab.id, name: tab.name, panes: tab.terminals.map { pane($0.terminal, $0) })
        })
    }
    var bySpace: [String: HerdrSpace] = [:]
    var matched = Set<String>()
    for space in spaces {
      let labeled = Set(terminals.filter { $0.details.labels?["jm.space"] == space.path }.map(\.address))
      if let herdr = window.space(of: space, labeled: labeled), !matched.contains(herdr.id) {
        matched.insert(herdr.id)
        bySpace[space.path] = view(herdr)
      }
    }
    let shown = Set(
      window.spaces.filter { $0.machine == nil }.flatMap { $0.tabs.flatMap { $0.terminals.map(\.terminal) } })
    let paneless = terminals.filter { terminal in
      terminal.state != "finished" && !shown.contains(terminal.address)
        && terminal.parent.map { byAddress[$0] == nil } != false
    }
    return Herdr(
      bySpace: bySpace, unmanaged: window.spaces.filter { !matched.contains($0.id) }.map(view),
      paneless: paneless.map { pane($0.address, nil) })
  }
}
