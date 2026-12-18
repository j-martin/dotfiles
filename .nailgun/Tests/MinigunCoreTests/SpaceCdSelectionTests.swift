import Testing

@testable import MinigunCore

@Suite struct SpaceCdSelectionTests {
  private let space = Space(path: "/spaces/20261216-PLT-10-fix")

  @Test func aSpaceOfSeveralFoldersShowsItsRepositories() {
    #expect(
      SpaceCdSelection.picked(space, offered: [0, 1, 2])
        == SpaceCdSelection(space: space, tab: SpaceCdSelection.repositoriesTab))
  }

  @Test func aSpaceOfOneFolderShowsItsFiles() {
    #expect(
      SpaceCdSelection.picked(space, offered: [1])
        == SpaceCdSelection(space: space, folder: 1, tab: SpaceCdSelection.filesTab))
  }

  @Test func theFolderMatchedShowsItsFiles() {
    #expect(
      SpaceCdSelection.picked(space, offered: [0, 1, 2], folder: 2)
        == SpaceCdSelection(space: space, folder: 2, tab: SpaceCdSelection.filesTab))
  }

  @Test func startsOnTheSpacesTab() {
    #expect(SpaceCdSelection().tab == SpaceCdSelection.spacesTab)
  }
}
