import Foundation

/// Where `space cd` is among its tabs: the space and directory picked so far, and the tab shown. Every picker shows the
/// same tabs, `Spaces`, `Repositories` (of the space picked), `Files` (of the directory picked), then the agents, links
/// and archived spaces, ←/→ moving between them.
public struct SpaceCdSelection: Equatable {
  /// The tab of every space.
  public static let spacesTab = 0
  /// The tab of the directories of the space picked.
  public static let repositoriesTab = 1
  /// The tab of the files under the directory picked.
  public static let filesTab = 2

  /// The space picked, nil before one is.
  public var space: Space?
  /// The choice of `space` picked (`SpaceCd.choices`, its root at 0), nil before one is.
  public var directory: Int?
  /// The tab shown.
  public var tab: Int

  /// Returns a selection.
  public init(space: Space? = nil, directory: Int? = nil, tab: Int = SpaceCdSelection.spacesTab) {
    self.space = space
    self.directory = directory
    self.tab = tab
  }

  /// Returns the selection once `space` is picked, `offered` its directories: the `directory` matched (e.g. by a pasted PR
  /// URL) or its only one offered shows its Files, else its Repositories.
  public static func picked(_ space: Space, offered: [Int], directory: Int? = nil) -> SpaceCdSelection {
    if let directory = directory ?? (offered.count == 1 ? offered[0] : nil) {
      return SpaceCdSelection(space: space, directory: directory, tab: filesTab)
    }
    return SpaceCdSelection(space: space, tab: repositoriesTab)
  }
}
