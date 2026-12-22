import Testing

@testable import NailgunFoundation

@Suite struct PaneReportTests {
  private let names = ["/s/a": "a", "/s/b": "b", "/s/catchall": "catchall"]

  private func mismatches(
    inPane: Bool = true, shownIn: String? = "/s/a", labeled: String? = "/s/a", byDirectory: [String] = ["/s/a"]
  ) -> [String] {
    return PaneReport.mismatches(
      inPane: inPane, shownIn: shownIn, labeled: labeled, byDirectory: byDirectory, names: names,
      catchall: "/s/catchall")
  }

  @Test func agreesWhenHerdrTheLabelAndTheDirectoryNameTheSameSpace() {
    #expect(mismatches().isEmpty)
    #expect(mismatches(byDirectory: []).isEmpty)
  }

  @Test func flagsALabelDisagreeingWithWhereHerdrShowsIt() {
    #expect(mismatches(shownIn: "/s/b") == ["labeled a, but shown in the Herdr space of b"])
  }

  @Test func flagsADirectoryInAnotherSpace() {
    #expect(mismatches(byDirectory: ["/s/b"]) == ["labeled a, but its directory is in b"])
    #expect(mismatches(labeled: nil, byDirectory: ["/s/b"]) == ["shown in a, but its directory is in b"])
  }

  @Test func neverHoldsItsDirectoryAgainstCatchall() {
    #expect(mismatches(shownIn: "/s/catchall", labeled: nil, byDirectory: ["/s/b"]).isEmpty)
  }

  @Test func flagsAnUnmanagedHerdrSpaceNoPaneAndSeveralHolders() {
    #expect(mismatches(shownIn: nil, labeled: nil, byDirectory: []) == ["it is in a Herdr space no space has"])
    #expect(mismatches(inPane: false, shownIn: nil, labeled: nil, byDirectory: []) == ["Herdr shows it in no pane"])
    #expect(mismatches(byDirectory: ["/s/a", "/s/b"]) == ["several spaces hold its directory: a, b"])
  }
}
