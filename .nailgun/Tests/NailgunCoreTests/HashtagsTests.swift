import Testing

@testable import NailgunCore

@Suite struct HashtagsTests {
  @Test func findsTheWordsMarkedWithAHash() {
    #expect(Hashtags.tags(in: "fix the bug #home #work-stuff, then #home again") == ["home", "work-stuff"])
  }

  @Test func skipsNumbersAnchorsAndHashesInsideWords() {
    #expect(Hashtags.tags(in: "see #123, https://a.io/page#anchor, a#b, ##x and C# #été") == ["été"])
  }
}
