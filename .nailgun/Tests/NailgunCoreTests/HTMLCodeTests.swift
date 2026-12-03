import Testing

@testable import NailgunCore

@Suite struct HTMLCodeTests {
  @Test func takesAPreBlockAsCode() {
    #expect(HTMLCode.isMonospaced(html: "<meta charset='utf-8'><pre><code>let a = 1\nlet b = 2</code></pre>"))
  }

  @Test func takesAMonospacedStyleAsCode() {
    let html = #"<div style="font-family: ui-monospace, SFMono-Regular, Menlo, monospace;"><span>x = 1</span></div>"#
    #expect(HTMLCode.isMonospaced(html: html))
  }

  @Test func doesNotTakeProseWithInlineCodeAsCode() {
    #expect(!HTMLCode.isMonospaced(html: "<p>Run <code>make</code> first.</p>"))
  }

  @Test func letsAProportionalStyleOverrideCode() {
    #expect(!HTMLCode.isMonospaced(html: #"<pre><span style="font-family: Helvetica">text</span></pre>"#))
  }

  @Test func doesNotTakeAnEmptyFragmentAsCode() {
    #expect(!HTMLCode.isMonospaced(html: "<pre>  </pre>"))
  }
}

@Suite struct ClipCodeQuoteTests {
  @Test func quotesCodeUnderItsPage() {
    #expect(
      ClipMarkdown.codeQuote("a `b`\n", source: ClipSource(title: "Docs", url: "https://x.dev"))
        == "[Docs](https://x.dev)\n\n```\na `b`\n```")
  }
}
