import Testing

@testable import NailgunCore

@Suite struct CSVTableTests {
  @Test func convertsTheHTMLTableWithPlainCells() {
    let html = """
      <p>Intro</p><table><tr><th>Name</th><th>Note</th></tr>\
      <tr><td><b>Café</b></td><td><a href="https://e.com">a, "b"</a></td></tr>\
      <tr><td colspan="2">x<br>y</td></tr></table>
      """
    #expect(CSVTable.csv(html: html, text: nil) == "Name,Note\r\nCafé,\"a, \"\"b\"\"\"\r\n\"x\ny\",\r\n")
  }

  @Test func convertsTabSeparatedTextWithQuotedCells() {
    #expect(CSVTable.csv(html: nil, text: "a\t\"b\nc\"\n1\t2,5\n") == "a,\"b\nc\"\r\n1,\"2,5\"\r\n")
  }

  @Test func prefersTheHTMLTable() {
    #expect(CSVTable.csv(html: "<table><tr><td>h</td></tr></table>", text: "t1\tt2") == "h\r\n")
  }

  @Test func returnsNilWithoutATable() {
    #expect(CSVTable.csv(html: "<p>x</p>", text: "just text") == nil)
  }

  @Test func convertsAMarkdownTable() {
    let text = """
      Some intro
      | Name | Note |
      |:-----|-----:|
      | a, b | say "hi" |
      | c \\| d | one<br>two |
      after
      """
    #expect(
      CSVTable.csv(html: nil, text: text)
        == "Name,Note\r\n\"a, b\",\"say \"\"hi\"\"\"\r\nc | d,\"one\ntwo\"\r\n")
  }

  @Test func readsMarkdownTablesWithoutOuterPipes() {
    #expect(MarkdownTable.rows(markdown: "a | b\n--- | ---\n1 | 2") == [["a", "b"], ["1", "2"]])
    #expect(MarkdownTable.rows(markdown: "a | b\nno delimiter") == nil)
    #expect(MarkdownTable.rows(markdown: "just text - with a dash") == nil)
  }
}
