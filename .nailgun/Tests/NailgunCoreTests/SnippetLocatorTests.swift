import Testing

@testable import NailgunCore

@Suite struct SnippetLocatorTests {
  private let contents = """
    name: Base
    snippets:
      - trigger: now
        prompts:
          - name: a
      - trigger: dt
        text: |-
          - not an item
    other: true
    """

  @Test func findsTheFirstSnippet() {
    #expect(SnippetLocator.line(ofSnippetAt: 0, in: contents) == 3)
  }

  @Test func skipsNestedLists() {
    #expect(SnippetLocator.line(ofSnippetAt: 1, in: contents) == 6)
  }

  @Test func returnsNilPastTheList() {
    #expect(SnippetLocator.line(ofSnippetAt: 2, in: contents) == nil)
  }

  @Test func returnsNilWithoutSnippets() {
    #expect(SnippetLocator.line(ofSnippetAt: 0, in: "name: x\n") == nil)
  }
}
