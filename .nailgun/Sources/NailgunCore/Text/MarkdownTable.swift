import Foundation

/// Converts a copied table, e.g. Google Sheets cells or a web page table, to a Markdown table, its first row as the
/// header.
public enum MarkdownTable {
  /// Returns the HTML `table` element as Markdown, nil without cells. Keeps emphasis, links and line breaks, ignores
  /// nested tables, and fills merged cells with empty ones.
  static func markdown(table: XMLNode) -> String? {
    let rowPath =
      "./*[local-name()='tr'] | ./*[local-name()='thead' or local-name()='tbody' or local-name()='tfoot']"
      + "/*[local-name()='tr']"
    var rows: [[String]] = []
    var pending: [Int: Int] = [:]
    for tr in (try? table.nodes(forXPath: rowPath)) ?? [] {
      var row: [String] = []
      func fillPending() {
        while let remaining = pending[row.count], remaining > 0 {
          pending[row.count] = remaining - 1
          row.append("")
        }
      }
      for cell in (try? tr.nodes(forXPath: "./*[local-name()='td' or local-name()='th']")) ?? [] {
        fillPending()
        let element = cell as? XMLElement
        let colspan = max(1, Int(element?.attribute(forName: "colspan")?.stringValue ?? "") ?? 1)
        let rowspan = max(1, Int(element?.attribute(forName: "rowspan")?.stringValue ?? "") ?? 1)
        for column in 0..<colspan {
          if rowspan > 1 {
            pending[row.count] = rowspan - 1
          }
          row.append(column == 0 ? escape(HTMLMarkdown.inlineText(cell.children ?? [])) : "")
        }
      }
      fillPending()
      rows.append(row)
    }
    return render(rows)
  }

  /// Returns tab-separated `text` as Markdown, nil when no line has a tab. Reads cells quoted by spreadsheets, which
  /// may hold tabs, newlines and doubled quotes.
  public static func markdown(tsv text: String) -> String? {
    var rows: [[String]] = [[]]
    var cell = ""
    var quoted = false
    var characters = text.makeIterator()
    var next = characters.next()
    while let character = next {
      next = characters.next()
      if quoted {
        if character == "\"" {
          if next == "\"" {
            cell.append("\"")
            next = characters.next()
          } else {
            quoted = false
          }
        } else {
          cell.append(character)
        }
      } else if character == "\"" && cell.isEmpty {
        quoted = true
      } else if character == "\t" {
        rows[rows.count - 1].append(cell)
        cell = ""
      } else if character == "\n" || character == "\r\n" {
        rows[rows.count - 1].append(cell)
        cell = ""
        rows.append([])
      } else {
        cell.append(character)
      }
    }
    if !cell.isEmpty || !rows[rows.count - 1].isEmpty {
      rows[rows.count - 1].append(cell)
    }
    if rows.last?.isEmpty == true {
      rows.removeLast()
    }
    guard rows.contains(where: { $0.count > 1 }) else {
      return nil
    }
    return render(rows.map { $0.map { escape($0.trimmingCharacters(in: .whitespaces)) } })
  }

  /// Returns `cell` safe in a table row: pipes escaped and newlines as `<br>`.
  private static func escape(_ cell: String) -> String {
    return cell.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\r\n", with: "<br>")
      .replacingOccurrences(of: "\n", with: "<br>")
  }

  /// Returns `rows` as a Markdown table, short rows padded, nil without rows.
  private static func render(_ rows: [[String]]) -> String? {
    let width = rows.map(\.count).max() ?? 0
    guard width > 0 else {
      return nil
    }
    func line(_ cells: [String]) -> String {
      let padded = cells + Array(repeating: "", count: width - cells.count)
      return "| " + padded.joined(separator: " | ") + " |"
    }
    let separator = line(Array(repeating: "---", count: width))
    return ([line(rows[0]), separator] + rows.dropFirst().map(line)).joined(separator: "\n")
  }
}
