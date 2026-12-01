import Testing

@testable import NailgunCore

@Suite struct HTMLMarkdownTests {
  @Test func convertsParagraphsWithEmphasisAndLinks() {
    let html = #"<p>Hello <b>world </b>and <i>you</i></p><p>See <a href="https://e.com">this</a></p>"#
    #expect(HTMLMarkdown.markdown(html: html) == "Hello **world** and *you*\n\nSee [this](https://e.com)")
  }

  @Test func convertsHeadings() {
    #expect(HTMLMarkdown.markdown(html: "<h1>Title</h1>\n<h3>Sub</h3>") == "# Title\n\n### Sub")
  }

  @Test func convertsNestedAndOrderedLists() {
    let html = "<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul><ol start=\"3\"><li>x<ol><li>y</li></ol></li></ol>"
    #expect(HTMLMarkdown.markdown(html: html) == "- a\n  - b\n- c\n\n3. x\n   1. y")
  }

  @Test func convertsCode() {
    #expect(
      HTMLMarkdown.markdown(html: "<p>Run <code>ls -l</code></p><pre>a\n  b\n</pre>")
        == "Run `ls -l`\n\n```\na\n  b\n```")
  }

  @Test func convertsGoogleDocs() {
    let html = """
      <meta charset="utf-8"><b style="font-weight:normal;" id="docs-internal-guid-1"><p dir="ltr">\
      <span style="font-weight:700;">Bold</span><span style="font-weight:400;"> plain </span>\
      <span style="font-style:italic;">it</span></p><ul><li dir="ltr"><p dir="ltr"><span>item</span></p></li></ul></b>
      """
    #expect(HTMLMarkdown.markdown(html: html) == "**Bold** plain *it*\n\n- item")
  }

  @Test func convertsQuotes() {
    #expect(HTMLMarkdown.markdown(html: "<blockquote><p>a</p><p>b</p></blockquote>") == "> a\n>\n> b")
  }

  @Test func convertsTablesBetweenParagraphs() {
    let html = "<p>T</p><table><tr><th>A</th></tr><tr><td><b>1</b></td></tr></table><p>U</p>"
    #expect(HTMLMarkdown.markdown(html: html) == "T\n\n| A     |\n| ----- |\n| **1** |\n\nU")
  }

  @Test func keepsLineBreaks() {
    #expect(HTMLMarkdown.markdown(html: "<p>a<br>b</p>") == "a\nb")
  }

  @Test func convertsImagesWithoutInlinedData() {
    let html = #"<p><img src="https://e.com/a.png" alt="A"> <img src="data:image/png;base64,AA" alt="B"></p>"#
    #expect(HTMLMarkdown.markdown(html: html) == "![A](https://e.com/a.png) B")
  }

  @Test func returnsNilWithoutText() {
    #expect(HTMLMarkdown.markdown(html: "<p> </p>") == nil)
  }

  @Test func fallsBackToTabSeparatedText() {
    #expect(HTMLMarkdown.markdown(html: nil, text: "a\tb") == "| a   | b   |\n| --- | --- |")
  }

  @Test func returnsNilForPlainText() {
    #expect(HTMLMarkdown.markdown(html: nil, text: "just text") == nil)
  }
}
