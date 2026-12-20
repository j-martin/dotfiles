import NailgunCore
import Testing

struct OpenFinderTests {
  @Test func opensAnExistingPathDirectlyWithoutItsDiffPrefix() {
    let existing: Set<String> = ["src/a.swift", "b/real.txt"]
    #expect(OpenFinder.directPath(" src/a.swift ", exists: existing.contains) == "src/a.swift")
    #expect(OpenFinder.directPath("a/src/a.swift", exists: existing.contains) == "src/a.swift")
    #expect(OpenFinder.directPath("b/real.txt", exists: existing.contains) == "b/real.txt")
    #expect(OpenFinder.directPath("swift", exists: existing.contains) == nil)
    #expect(OpenFinder.directPath("", exists: { _ in true }) == nil)
  }

  @Test func listsTheFilesSortedAndCut() {
    #expect(OpenFinder.files("b\n\na\nc\n", limit: 2) == ["a", "b"])
    #expect(OpenFinder.allTitle(count: 3) == "All")
    #expect(OpenFinder.allTitle(count: OpenFinder.allLimit) == "All (first 100000)")
  }
}
