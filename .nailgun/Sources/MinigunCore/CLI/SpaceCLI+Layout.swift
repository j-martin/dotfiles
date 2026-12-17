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
      print(entry.space.folder + (entry.herdr == nil ? "\t(no Herdr space)" : ""))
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
    return [pane.terminal, what, Paths.abbreviate(pane.liveFolder ?? pane.folder ?? ""), labels]
      .filter { !$0.isEmpty }.joined(separator: "\t")
  }
}
