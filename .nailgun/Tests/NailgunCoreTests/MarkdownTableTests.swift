import Testing

@testable import NailgunCore

@Suite struct MarkdownTableTests {
  static let sheetsHTML = """
    <meta charset='utf-8'><google-sheets-html-origin><style type="text/css"><!--td {border: 1px solid;}--></style>\
    <table xmlns="http://www.w3.org/1999/xhtml" cellspacing="0" dir="ltr" border="1"><colgroup><col width="100"/>\
    </colgroup><tbody><tr style="height:21px;"><td data-sheets-value="{&quot;1&quot;:2}">Name</td><td>Price</td></tr>\
    <tr><td>Café</td><td>3</td></tr></tbody></table>
    """

  @Test func rendersAGoogleSheetsTable() {
    #expect(MarkdownTable.markdown(html: Self.sheetsHTML) == "| Name | Price |\n| --- | --- |\n| Café | 3 |")
  }

  @Test func keepsLinks() {
    let html = #"<table><tr><th>Site</th></tr><tr><td><a href="https://e.com/a b">E  x</a></td></tr></table>"#
    #expect(MarkdownTable.markdown(html: html) == "| Site |\n| --- |\n| [E x](https://e.com/a%20b) |")
  }

  @Test func escapesPipesAndKeepsLineBreaks() {
    let html = "<table><tr><td>a | b</td></tr><tr><td>c<br>d\n  e</td></tr></table>"
    #expect(MarkdownTable.markdown(html: html) == "| a \\| b |\n| --- |\n| c<br>d e |")
  }

  @Test func fillsMergedCellsWithEmptyOnes() {
    let html = """
      <table><thead><tr><th colspan="2">A</th><th>B</th></tr></thead>\
      <tbody><tr><td rowspan="2">1</td><td>2</td><td>3</td></tr><tr><td>4</td><td>5</td></tr></tbody></table>
      """
    #expect(
      MarkdownTable.markdown(html: html)
        == "| A |  | B |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n|  | 4 | 5 |")
  }

  @Test func padsShortRows() {
    #expect(
      MarkdownTable.markdown(html: "<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>")
        == "| a | b |\n| --- | --- |\n| c |  |")
  }

  @Test func ignoresNestedTables() {
    let html = "<table><tr><td>a<table><tr><td>x</td></tr></table></td></tr></table>"
    #expect(MarkdownTable.markdown(html: html) == "| a |\n| --- |")
  }

  @Test func returnsNilWithoutATable() {
    #expect(MarkdownTable.markdown(html: "<p>Hello</p>") == nil)
  }

  @Test func rendersTabSeparatedText() {
    #expect(MarkdownTable.markdown(tsv: "Name\tPrice\nCafé\t3\n") == "| Name | Price |\n| --- | --- |\n| Café | 3 |")
  }

  @Test func readsQuotedTabSeparatedCells() {
    #expect(
      MarkdownTable.markdown(tsv: "a\t\"b\nc\"\n\"say \"\"hi\"\"\"\td")
        == "| a | b<br>c |\n| --- | --- |\n| say \"hi\" | d |")
  }

  @Test func returnsNilForTextWithoutTabs() {
    #expect(MarkdownTable.markdown(tsv: "just a line\nand another") == nil)
  }

  @Test func prefersTheHTMLTable() {
    #expect(
      MarkdownTable.markdown(html: "<table><tr><td>h</td></tr></table>", text: "t1\tt2")
        == "| h |\n| --- |")
  }

  @Test func fallsBackToTheText() {
    #expect(MarkdownTable.markdown(html: "<p>x</p>", text: "a\tb") == "| a | b |\n| --- | --- |")
  }
}
