import Foundation

/// The running terminals of the spaces that Herdr shows in no pane, e.g. left parked by a move that failed half way,
/// and putting them back in their space's Herdr space.
public enum PanelessTerminals {
  /// Returns the terminals to put back, by the path of their space, in the order given: live, started by no agent
  /// (a sub-agent has no pane on purpose), labeled `jm.space` with one of `spaces`, or its directory's name (what
  /// another machine labels with, not knowing its path here, e.g. `catchall` for the phone's new shells), not being
  /// shown already (no `herdr.space` label) and in none of the panes `shown`.
  public static func find(_ terminals: [HcCoreTerminal], shown: Set<String>, spaces: Set<String>) -> [String: [String]]
  {
    var named: [String: String] = [:]
    for path in spaces {
      named[(path as NSString).lastPathComponent] = path
    }
    var found: [String: [String]] = [:]
    for terminal in terminals {
      let labels = terminal.details.labels ?? [:]
      guard terminal.state == "live", terminal.parent == nil, !shown.contains(terminal.address),
        (labels["herdr.space"] ?? "").isEmpty, let label = labels["jm.space"],
        let space = spaces.contains(label) ? label : label.contains("/") ? nil : named[label]
      else {
        continue
      }
      found[space, default: []].append(terminal.address)
    }
    return found
  }

  /// Puts the running terminals of `spaces` that Herdr shows in no pane back, each in a new tab of the Herdr space of
  /// its space (a new Herdr space when it has none), without focusing them: Herdr shows a terminal labeled with a
  /// Herdr space and a tab it does not know as a new tab. Reports each one put back; returns how many were.
  @discardableResult
  public static func restore(in spaces: [Space], report: (String) -> Void) throws -> Int {
    guard HerdrSocket.isAvailable else {
      return 0
    }
    let window = try LiveHerdr().layout()
    let shown = Set(window.spaces.flatMap(\.tabs).flatMap(\.terminals).map(\.terminal))
    let terminals = try HcSocket.terminals()
    let found = find(terminals, shown: shown, spaces: Set(spaces.map(\.path)))
    var restored = 0
    for space in spaces {
      guard let lost = found[space.path] else {
        continue
      }
      let name = (space.path as NSString).lastPathComponent
      let labeled = Set(
        terminals.filter { [space.path, name].contains($0.details.labels?["jm.space"]) }.map(\.address)
      ).subtracting(lost)
      let herdrSpace =
        SpaceAdopt.target(in: window, of: space, labeled: labeled, moving: lost)?.id ?? SpaceAdopt.freshId("sp")
      for terminal in lost {
        // A terminal labeled with the space's name gets its path, so the layout counts it in its space.
        try HcSocket.label(
          terminal, ["herdr.space": herdrSpace, "herdr.tab": SpaceAdopt.freshId("tb"), "jm.space": space.path])
        report("Put back \(terminal), running without a pane, in a new tab of \(space.displayName)")
        restored += 1
      }
    }
    return restored
  }
}
