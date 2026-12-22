import Testing

@testable import NailgunFoundation

@Suite struct SpaceCLIArgumentsTests {
  @Test func pickIsAFlagOfRmAndNote() throws {
    for command in ["rm", "note", "changes"] {
      let parsed = try Arguments([command, "--pick"], valued: SpaceCLI.valuedOptions)
      #expect(parsed.flag("pick"))
    }
  }

  @Test func readsTheFormerFolderFlagsAsDirectoryOnes() throws {
    let parsed = try Arguments(["add", "--folders", "--folder"], valued: SpaceCLI.valuedOptions)
    #expect(parsed.flag("directories"))
    #expect(parsed.flag("directory"))
  }

  @Test func reviewTakesThePullRequestsPickedWithPickPR() throws {
    let parsed = try Arguments(
      ["review", "url", "--populate"] + SpaceReview.pickArguments(["a", "b"]), valued: SpaceCLI.valuedOptions)
    #expect(parsed.values("pick-pr") == ["a", "b"])
  }
}
