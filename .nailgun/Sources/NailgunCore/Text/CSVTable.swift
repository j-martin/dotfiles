import Foundation

/// Converts a copied table, e.g. Google Sheets cells or a web page table, to CSV (RFC 4180).
public enum CSVTable {
  /// Returns the first table of `html` as CSV, its cells as plain text, else the tab-separated `text`, else its first
  /// Markdown table, nil without any. Parses HTML: not on the main thread.
  public static func csv(html: String?, text: String?) -> String? {
    if let html, let table = HTMLMarkdown.firstTable(html: html) {
      let rows = MarkdownTable.rows(table: table, read: HTMLMarkdown.plainText)
      if !rows.isEmpty {
        return render(rows)
      }
    }
    return text.flatMap { MarkdownTable.rows(tsv: $0) ?? MarkdownTable.rows(markdown: $0) }.map(render)
  }

  /// Returns `rows` as CSV lines ending with CRLF.
  static func render(_ rows: [[String]]) -> String {
    return rows.map { $0.map(field).joined(separator: ",") + "\r\n" }.joined()
  }

  /// Returns `cell` as a CSV field, quoted with its quotes doubled when it holds a comma, a quote or a line break.
  private static func field(_ cell: String) -> String {
    guard cell.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else {
      return cell
    }
    return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }
}
