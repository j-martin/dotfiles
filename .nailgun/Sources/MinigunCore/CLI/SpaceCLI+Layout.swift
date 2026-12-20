import Foundation

extension SpaceCLI {
  /// A space and its Herdr space, as `space layout --json` prints it.
  struct LayoutSpace: Encodable {
    var space: SpaceSummary
    var herdr: SpaceLayout.HerdrSpace?
  }

  /// What `space layout --json` prints.
  struct LayoutOutput: Encodable {
    var spaces: [LayoutSpace]
    var unmanaged: [SpaceLayout.HerdrSpace]
    var paneless: [SpaceLayout.Pane]
  }

  /// Runs `space layout [--json]`: prints every space (`space list`'s) with its Herdr space, tabs and panes, each
  /// pane's terminal with its labels (`SpaceLayout`), then the Herdr spaces no space has and the terminals in no pane;
  /// without Herdr, only the spaces.
  static func layout(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let spaces = SpaceStore(root: settings.root).list()
    var herdr = SpaceLayout.Herdr(bySpace: [:], unmanaged: [], paneless: [])
    if HcSocket.isAvailable, HerdrSocket.isAvailable {
      herdr = SpaceLayout.make(spaces: spaces, window: try LiveHerdr().layout(), terminals: try HcSocket.terminals())
    }
    let output = LayoutOutput(
      spaces: spaces.map { LayoutSpace(space: SpaceSummary($0, settings: settings), herdr: herdr.bySpace[$0.path]) },
      unmanaged: herdr.unmanaged, paneless: herdr.paneless)
    if arguments.flag("json") {
      printJSON(output)
      return 0
    }
    for entry in output.spaces {
      print(entry.space.directory + (entry.herdr == nil ? "\t(no Herdr space)" : ""))
      entry.herdr.map(printTabs)
    }
    for unmanaged in output.unmanaged {
      print("⚠️ " + (unmanaged.machine.map { $0 + ": " } ?? "") + unmanaged.name + "\t(no space)")
      printTabs(unmanaged)
    }
    if !output.paneless.isEmpty {
      print("In no pane")
      for pane in output.paneless {
        print("  " + paneLine(pane))
      }
    }
    return 0
  }

  private static func printTabs(_ herdr: SpaceLayout.HerdrSpace) {
    for tab in herdr.tabs {
      print("  " + tab.name)
      for pane in tab.panes {
        print("    " + paneLine(pane))
      }
    }
  }

  private static func paneLine(_ pane: SpaceLayout.Pane) -> String {
    let what = [pane.app, pane.status].compactMap { $0 }.joined(separator: " ")
    let labels = pane.labels.keys.sorted().map { "\($0)=\(pane.labels[$0] ?? "")" }.joined(separator: " ")
    return [pane.terminal, what, Paths.abbreviate(pane.liveDirectory ?? pane.directory ?? ""), labels]
      .filter { !$0.isEmpty }.joined(separator: "\t")
  }

  /// Runs `space herdr pane [terminal] [--json]`: tells everything known of a Herdr terminal (`$HC_TERMINAL_ID`, the
  /// caller's, without one): where Herdr shows it, its label, directories and program, the spaces holding its directory,
  /// what `space herdr arrange` would do with it, and where those disagree (`PaneReport`).
  static func pane(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let environment = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"].flatMap { $0.isEmpty ? nil : $0 }
    guard let address = arguments.positionals.first ?? environment else {
      throw SpaceStore.Failure(description: "Name a Herdr terminal, or run it in one ($HC_TERMINAL_ID is not set)")
    }
    guard HcSocket.isAvailable, HerdrSocket.isAvailable else {
      throw SpaceStore.Failure(description: "Herdr is not running")
    }
    let store = SpaceStore(root: settings.root)
    let spaces = store.list()
    let herdr = LiveHerdr()
    let window = try herdr.layout()
    let terminals = try HcSocket.terminals()
    guard let terminal = terminals.first(where: { $0.address == address }) else {
      throw SpaceStore.Failure(description: "No Herdr terminal \(address)")
    }
    let archived = Set(store.list(archived: true).map { store.root + "/" + $0.directory })
    let facts = try herdr.facts(spaces: spaces.map(\.path), archived: archived)
    let plan = SpacePlan.make(layout: window, facts: facts, store: store)
    let layout = SpaceLayout.make(spaces: spaces, window: window, terminals: terminals)
    var found: (pane: SpaceLayout.Pane, space: SpaceLayout.HerdrSpace?, tab: String?, shownIn: String?)?
    let shown = layout.bySpace.map { ($0.value, Optional($0.key)) } + layout.unmanaged.map { ($0, String?.none) }
    for (herdrSpace, path) in shown {
      for tab in herdrSpace.tabs {
        if let pane = tab.panes.first(where: { $0.terminal == address }) {
          found = (pane, herdrSpace, tab.name, path)
        }
      }
    }
    let pane =
      found?.pane ?? layout.paneless.first { $0.terminal == address }
      ?? SpaceLayout.Pane(
        pane: nil, terminal: address, app: terminal.status?.app, name: terminal.details.name, state: terminal.state,
        status: terminal.status?.state, parent: terminal.parent, directory: terminal.details.cwd,
        liveDirectory: terminal.details.foreground?.cwd, command: terminal.details.foreground?.argv,
        labels: terminal.details.labels ?? [:], children: [])
    let directory = facts.strayDirectory(of: address)
    var byDirectory = directory.map { store.which($0, homeRoot: false, among: spaces).map(\.space.path) } ?? []
    let home = SpaceStore.normalize(Paths.expand("~"))
    let entry = directory.map { SpaceStore.normalize($0) }.flatMap { path -> String? in
      path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1).split(separator: "/").first ?? "") : nil
    }
    if byDirectory.isEmpty, let directory, entry.map({ facts.homeEntries?.contains($0) ?? true }) ?? true,
      GitRepository.root(of: SpaceStore.normalize(directory), exists: { FileManager.default.fileExists(atPath: $0) })
        == home
    {
      // The home directory's own repository is the `root: ~` space's (dotfiles), as `space herdr arrange` counts it.
      byDirectory = store.which(directory, homeRoot: true, among: spaces).map(\.space.path)
    }
    var names = Dictionary(spaces.map { ($0.path, $0.displayName) }, uniquingKeysWith: { first, _ in first })
    for path in archived {
      names[path] = (path as NSString).lastPathComponent + " (archived)"
    }
    let report = PaneReport(
      pane: pane, herdrSpace: found?.space?.name, machine: found?.space?.machine, tab: found?.tab,
      shownIn: found?.shownIn, labeled: facts.labels[address] ?? facts.archivedLabels[address], directory: directory,
      byDirectory: byDirectory, arrange: arrangeVerdict(address, plan: plan),
      arrangeChanges: plan.strays.contains { $0.terminal == address }
        || plan.moves.contains { $0.terminals.contains(address) }, names: names,
      catchall: store.root + "/" + SpaceName.catchall)
    if arguments.flag("json") {
      printJSON(report)
    } else {
      print(report.lines(names: names).joined(separator: "\n"))
    }
    return 0
  }

  /// Returns what `space herdr arrange` would do with the terminal `address` in `plan`.
  private static func arrangeVerdict(_ address: String, plan: SpacePlan) -> String {
    if let stray = plan.strays.first(where: { $0.terminal == address }) {
      let holder = stray.holder.map { "\($0.name)'s directory" } ?? "no space's directory"
      return "asks what to do: labeled \(stray.label.name), it is in \(holder)"
    }
    if let move = plan.moves.first(where: { $0.terminals.contains(address) }) {
      return "moves it to \(move.to.name)" + (move.whole ? ", with its tab" : "")
    }
    if plan.ambiguous.contains(where: { $0.terminal == address }) {
      return "leaves it: several spaces hold its directory"
    }
    return "leaves it where it is"
  }
}
