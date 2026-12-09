import Testing

@testable import NailgunCore

@Suite struct MarkdownTests {
  @Test func linkEscapesTheTitleAndURL() {
    #expect(Markdown.link(title: "A  [b]", url: "https://e.com/a b)") == #"[A \[b\]](https://e.com/a%20b%29)"#)
  }

  @Test func quoteDropsTrailingNewlines() {
    #expect(Markdown.quote("a\n\nb\n") == "> a\n>\n> b")
  }

  @Test func inlineCodeOutrunsTheBackticksOfItsText() {
    #expect(Markdown.inlineCode("x") == "`x`")
    #expect(Markdown.inlineCode("`x`") == "`` `x` ``")
  }

  @Test func inlineCodeIsOneLineOnly() {
    #expect(Markdown.inlineCode("a\nb") == nil)
  }

  @Test func detailsCollapseTheText() {
    #expect(Markdown.details("a\n", summary: "S") == "<details>\n<summary>S</summary>\n\na\n\n</details>")
  }
}
