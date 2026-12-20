import Testing

@testable import MinigunCore

@Suite struct PaneReportTests {
  private let names = ["/s/a": "a", "/s/b": "b", "/s/catchall": "catchall"]

  private func mismatches(
    inPane: Bool = true, shownIn: String? = "/s/a", labeled: String? = "/s/a", byFolder: [String] = ["/s/a"]
  ) -> [String] {
    return PaneReport.mismatches(
      inPane: inPane, shownIn: shownIn, labeled: labeled, byFolder: byFolder, names: names, catchall: "/s/catchall")
  }

  @Test func agreesWhenHerdrTheLabelAndTheFolderNameTheSameSpace() {
    #expect(mismatches().isEmpty)
    #expect(mismatches(byFolder: []).isEmpty)
  }

  @Test func flagsALabelDisagreeingWithWhereHerdrShowsIt() {
    #expect(mismatches(shownIn: "/s/b") == ["labeled a, but shown in the Herdr space of b"])
  }

  @Test func flagsAFolderInAnotherSpace() {
    #expect(mismatches(byFolder: ["/s/b"]) == ["labeled a, but its folder is in b"])
    #expect(mismatches(labeled: nil, byFolder: ["/s/b"]) == ["shown in a, but its folder is in b"])
  }

  @Test func neverHoldsItsFolderAgainstCatchall() {
    #expect(mismatches(shownIn: "/s/catchall", labeled: nil, byFolder: ["/s/b"]).isEmpty)
  }

  @Test func flagsAnUnmanagedHerdrSpaceNoPaneAndSeveralHolders() {
    #expect(mismatches(shownIn: nil, labeled: nil, byFolder: []) == ["it is in a Herdr space no space has"])
    #expect(mismatches(inPane: false, shownIn: nil, labeled: nil, byFolder: []) == ["Herdr shows it in no pane"])
    #expect(mismatches(byFolder: ["/s/a", "/s/b"]) == ["several spaces hold its folder: a, b"])
  }
}
