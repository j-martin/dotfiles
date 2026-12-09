import Foundation
import MinigunCore

/// Where a path is among the spaces of `~/src/spaces`, for Herdr.
public struct HerdrSpaceMatch: Equatable, Sendable {
  public var space: Space
  /// The path through the space folder, e.g. `<space>/contexts/notes/x.md` for a file of a `contexts/` folder.
  public var path: String
  /// The folders whose terminals belong to the space: its folder, its `root:` and the targets of its `contexts/` links.
  public var folders: [String]
  /// The Herdr space showing the space, nil when none does.
  public var herdr: HerdrSpace?

  /// Returns a match.
  public init(space: Space, path: String, folders: [String], herdr: HerdrSpace?) {
    self.space = space
    self.path = path
    self.folders = folders
    self.herdr = herdr
  }

  /// Returns whether a terminal in `folder` belongs to the space.
  public func holds(_ folder: String?) -> Bool {
    return folders.contains { HerdrFinder.isUnder(folder, folder: $0) }
  }

  /// Returns the path to reference from a terminal in `cwd`: through the space folder when the terminal is in it, so
  /// the space root's agent reads `@infra/x.go`, else the path as the editor gave it.
  public func referencePath(_ path: String, cwd: String?) -> String {
    return HerdrFinder.isUnder(cwd, folder: space.path) ? self.path : path
  }
}

/// Matches paths to their space and spaces to their Herdr space.
public enum HerdrSpaceFinder {
  /// Returns the Herdr space of this machine showing `space`: the one opened on its folder, else the one named after it.
  public static func herdrSpace(of space: Space, in layout: HerdrLayout?) -> HerdrSpace? {
    let local = (layout?.spaces ?? []).filter { $0.machine == nil }
    return local.first { $0.folder == space.path } ?? local.first { $0.name == space.displayName }
  }

  /// Returns, of the spaces holding a path (`which` matches), the one shown in Herdr, else the first. `folders` gives
  /// the folders of a space, see `HerdrSpaceMatch.folders`.
  public static func pick(
    _ matches: [SpaceStore.Match], layout: HerdrLayout?, folders: (Space) -> [String]
  ) -> HerdrSpaceMatch? {
    let found = matches.map { match in
      HerdrSpaceMatch(
        space: match.space, path: match.path, folders: folders(match.space),
        herdr: herdrSpace(of: match.space, in: layout))
    }
    return found.first { $0.herdr?.active == true } ?? found.first
  }

  /// Returns the space of the agent in `terminal`, among `spaces`: the one its `jm.space` `label` names, else the one
  /// whose Herdr space shows the terminal, else the one `which` finds holding its `cwd`, else nil.
  public static func agentSpace(
    terminal: String, label: String?, cwd: String?, spaces: [Space], layout: HerdrLayout?,
    which: (String) -> [SpaceStore.Match]
  ) -> Space? {
    if let label, let labeled = spaces.first(where: { $0.path == label }) {
      return labeled
    }
    let shown = spaces.first { space in
      herdrSpace(of: space, in: layout)?.tabs.contains { $0.terminals.contains { $0.terminal == terminal } } == true
    }
    if let shown {
      return shown
    }
    return cwd.flatMap { which($0).first?.space }
  }

  /// Returns the space holding `path` in `store`, a `root:` of the home folder not counting (see `SpaceStore.which`).
  public static func find(_ path: String, store: SpaceStore, layout: HerdrLayout?) -> HerdrSpaceMatch? {
    return pick(store.which(path, homeRoot: false), layout: layout) { store.folders(of: $0, homeRoot: false) }
  }
}
