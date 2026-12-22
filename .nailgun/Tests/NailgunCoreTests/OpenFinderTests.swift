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

  @Test func createsWhatTheQueryNamesWhenAskedWhateverItLooksLike() {
    #expect(OpenFinder.typedPath(" Dockerfile ") == "Dockerfile")
    #expect(OpenFinder.typedPath("notes/TODO") == "notes/TODO")
    #expect(OpenFinder.typedPath("notes/") == nil)
    #expect(OpenFinder.typedPath("  ") == nil)
  }

  @Test func offersToCreateAPathNotThere() {
    let listed = OpenFinder.Listed(["src/a.swift", "README.md"])
    #expect(OpenFinder.newPath(" notes/todo.md ", listed: listed) == "notes/todo.md")
    #expect(OpenFinder.newPath("b.swift", listed: listed) == "b.swift")
    #expect(OpenFinder.newPath("a.swift", listed: listed) == nil)
    #expect(OpenFinder.newPath("src/a.swift", listed: listed) == nil)
    #expect(OpenFinder.newPath("swift", listed: listed) == nil)
    #expect(OpenFinder.newPath("open file.md", listed: listed) == nil)
    #expect(OpenFinder.newPath("notes/", listed: listed) == nil)
  }

  @Test func listsTheFilesSortedAndCut() {
    #expect(OpenFinder.files("b\n\na\nc\n", limit: 2) == ["a", "b"])
    #expect(OpenFinder.allTitle(count: 3) == "All")
    #expect(OpenFinder.allTitle(count: OpenFinder.allLimit) == "All (first 100000)")
  }
}
