import Foundation

/// `space arrange`: lays Herdr out after the spaces of `~/src/spaces`. Every terminal goes to its space (`space plan`:
/// its `jm.space` label, else its folder, else catchall) with `space adopt`, a whole tab keeping its name; the Herdr
/// spaces the moves emptied close; then each space without a Herdr space gets one, named after it, with a shell in its
/// start folder.
public struct SpaceArrange {
  public var store: SpaceStore
  public var report: (String) -> Void

  /// Returns the arranger of the spaces of `store`, telling what it does to `report`.
  public init(store: SpaceStore, report: @escaping (String) -> Void) {
    self.store = store
    self.report = report
  }

  /// Returns the spaces of `spaces` without a Herdr space in `window`, see `HerdrWindow.space(of:labeled:)`, from the
  /// terminals' `jm.space` `labels`.
  public static func missing(_ spaces: [Space], in window: HerdrWindow, labels: [String: String]) -> [Space] {
    return spaces.filter { space in
      window.space(of: space, labeled: Set(labels.filter { $0.value == space.path }.keys)) == nil
    }
  }

  /// Returns the Herdr spaces of `sources` left without a terminal in `window`.
  public static func emptied(_ sources: Set<String>, in window: HerdrWindow) -> [String] {
    return window.spaces.filter { sources.contains($0.id) && $0.tabs.allSatisfy(\.terminals.isEmpty) }.map(\.id)
  }

  /// Arranges Herdr, see `SpaceArrange`, only telling what it would do with `dryRun`.
  public func arrange(dryRun: Bool = false) throws {
    let herdr = LiveHerdr()
    var spaces = store.list()
    let plan = SpacePlan.make(
      layout: try herdr.layout(), facts: try herdr.facts(spaces: spaces.map(\.path)), store: store)
    if plan.moves.contains(where: { $0.to.path == store.root + "/" + SpaceName.catchall }), !dryRun {
      try store.ensureCatchall()
      spaces = store.list()
    }
    var sources = Set<String>()
    for move in plan.moves {
      let what = "\(move.terminals.joined(separator: " ")) (\(move.from.tabName)) to \(move.to.name)"
      guard !dryRun else {
        report("Would move " + what)
        continue
      }
      guard let target = store.find(move.to.path) else {
        report("Not moving \(what): no space there")
        continue
      }
      let shown = try herdr.layout()
      guard move.terminals.allSatisfy({ shown.place(of: $0) != nil }) else {
        report("Not moving \(what): it moved meanwhile")
        continue
      }
      let named = !move.from.tabName.allSatisfy(\.isNumber)
      try SpaceAdopt().adopt(move.terminals, into: target, name: move.whole && named ? move.from.tabName : "")
      sources.insert(move.from.space)
      report("Moved " + what)
    }
    for item in plan.ambiguous {
      report(
        "Left \(item.terminal) (\(item.from.tabName)): several spaces hold it, "
          + item.candidates.joined(separator: ", "))
    }
    for id in Self.emptied(sources, in: try herdr.layout()) {
      try HerdrSocket.run("space.close", arguments: ["id": id, "confirmed": true])
    }
    let moved = Set(plan.moves.map(\.to.path))
    let missing = Self.missing(
      spaces, in: try herdr.layout(), labels: try herdr.facts(spaces: spaces.map(\.path)).labels
    ).filter { !dryRun || !moved.contains($0.path) }
    for space in missing {
      guard !dryRun else {
        report("Would open the Herdr space \(space.displayName)")
        continue
      }
      _ = try herdr.open(space, folder: space.start, argv: [], tabName: nil, window: try herdr.layout())
      report("Opened the Herdr space \(space.displayName)")
    }
    if !dryRun, let caller = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"], !caller.isEmpty {
      try? herdr.focus(terminal: caller)
    }
    if plan.moves.isEmpty && missing.isEmpty {
      report("Every terminal is in its space, every space has its Herdr space")
    }
  }
}
