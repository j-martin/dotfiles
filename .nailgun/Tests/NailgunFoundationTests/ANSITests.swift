import Testing

@testable import NailgunFoundation

@Suite struct ANSITests {
  private let colored = "\u{1B}[38;5;81mlet\u{1B}[0m answer \u{1B}[1;31m=\u{1B}[0m 42"

  @Test func strippingDropsTheEscapeSequencesOnly() {
    #expect(ANSI.strip(colored) == "let answer = 42")
    #expect(ANSI.strip("plain") == "plain")
  }

  @Test func clippingCountsTheCharactersShownNotTheEscapes() {
    let clipped = ANSI.clip(colored, 5)
    #expect(ANSI.strip(clipped) == "let a")
    #expect(clipped.hasSuffix(ANSI.reset))
    #expect(clipped.contains("\u{1B}[1;31m"))
  }

  @Test func clippingPlainTextAddsNoReset() {
    #expect(ANSI.clip("hello world", 5) == "hello")
  }
}
