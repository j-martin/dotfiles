import Foundation

/// The running terminals of the spaces that Herdr shows in no pane, e.g. left parked by a move that failed half way,
/// and putting them back in their space's Herdr space.
public enum PanelessTerminals {
  /// Returns the terminals to put back, by the path of their space, in the order given: live, started by no agent
  /// (a sub-agent has no pane on purpose), labeled `jm.space` with one of `spaces`, not being shown already (no
  /// `herdr.space` label) and in none of the panes `shown`.
  public static func find(_ terminals: [HcCoreTerminal], shown: Set<String>, spaces: Set<String>) -> [String: [String]]
  {
    var found: [String: [String]] = [:]
    for terminal in terminals {
      let labels = terminal.details.labels ?? [:]
      guard terminal.state == "live", terminal.parent == nil, !shown.contains(terminal.address),
        (labels["herdr.space"] ?? "").isEmpty, let space = labels["jm.space"], spaces.contains(space)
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
      let labeled = Set(
        terminals.filter { $0.details.labels?["jm.space"] == space.path }.map(\.address)
      ).subtracting(lost)
      let herdrSpace =
        SpaceAdopt.target(in: window, of: space, labeled: labeled, moving: lost)?.id ?? SpaceAdopt.freshId("sp")
      for terminal in lost {
        try HcSocket.label(terminal, ["herdr.space": herdrSpace, "herdr.tab": SpaceAdopt.freshId("tb")])
        report("Put back \(terminal), running without a pane, in a new tab of \(space.displayName)")
        restored += 1
      }
    }
    return restored
  }
}
