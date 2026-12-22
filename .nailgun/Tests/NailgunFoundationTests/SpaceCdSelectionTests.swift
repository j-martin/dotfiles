import Testing

@testable import NailgunFoundation

@Suite struct SpaceCdSelectionTests {
  private let space = Space(path: "/spaces/20261216-PLT-10-fix")

  @Test func aSpaceOfSeveralDirectoriesShowsItsRepositories() {
    #expect(
      SpaceCdSelection.picked(space, offered: [0, 1, 2])
        == SpaceCdSelection(space: space, tab: SpaceCdSelection.repositoriesTab))
  }

  @Test func aSpaceOfOneDirectoryShowsItsFiles() {
    #expect(
      SpaceCdSelection.picked(space, offered: [1])
        == SpaceCdSelection(space: space, directory: 1, tab: SpaceCdSelection.filesTab))
  }

  @Test func theDirectoryMatchedShowsItsFiles() {
    #expect(
      SpaceCdSelection.picked(space, offered: [0, 1, 2], directory: 2)
        == SpaceCdSelection(space: space, directory: 2, tab: SpaceCdSelection.filesTab))
  }

  @Test func startsOnTheSpacesTab() {
    #expect(SpaceCdSelection().tab == SpaceCdSelection.spacesTab)
  }
}
