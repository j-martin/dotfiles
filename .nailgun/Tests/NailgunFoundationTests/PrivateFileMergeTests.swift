import Testing

@testable import NailgunFoundation

@Suite struct PrivateFileMergeTests {
  @Test func keepsTheLineAfterSkipNextOfTheDestination() {
    let source = "a\n# mesh-private: skip-next\nexport HOST=mac\nb-new\n"
    let destination = "a\n# mesh-private: skip-next\nexport HOST=pi\nb\n"
    #expect(
      PrivateFileMerge.merge(source: source, destination: destination)
        == "a\n# mesh-private: skip-next\nexport HOST=pi\nb-new\n")
  }

  @Test func keepsTheBlockOfTheDestinationWhateverItsLength() {
    let source = "x\n# mesh-private: skip-begin\none\ntwo\n# mesh-private: skip-end\ny2\n"
    let destination = "x\n# mesh-private: skip-begin\nmine\n# mesh-private: skip-end\ny\n"
    #expect(
      PrivateFileMerge.merge(source: source, destination: destination)
        == "x\n# mesh-private: skip-begin\nmine\n# mesh-private: skip-end\ny2\n")
  }

  @Test func seedsAPartTheDestinationLacks() {
    let source = "a\n// mesh-private: skip-next\nlocal\n"
    #expect(PrivateFileMerge.merge(source: source, destination: "a\n") == source)
  }

  @Test func findsTheMarkers() {
    #expect(PrivateFileMerge.hasMarkers("# mesh-private: skip-begin\n"))
    #expect(!PrivateFileMerge.hasMarkers("# nothing\n"))
    #expect(PrivateFileMerge.regions(["# mesh-private: skip-begin", "a", "b"]) == [1..<3])
  }
}
