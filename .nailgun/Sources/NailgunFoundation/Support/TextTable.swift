import Foundation

/// A table of text for a terminal: the columns padded to line up, the last one left as it is.
public enum TextTable {
  /// The widths of the columns of `rows`, the header included.
  public static func widths(_ rows: [[String]]) -> [Int] {
    let count = rows.map(\.count).max() ?? 0
    return (0..<count).map { column in rows.map { column < $0.count ? $0[column].count : 0 }.max() ?? 0 }
  }

  /// The line of `cells`, each but the last padded to its width of `widths`, two spaces between them.
  public static func line(_ cells: [String], widths: [Int]) -> String {
    return cells.enumerated().map { column, cell in
      column == cells.count - 1 || column >= widths.count
        ? cell : cell.padding(toLength: widths[column], withPad: " ", startingAt: 0)
    }.joined(separator: "  ")
  }

  /// The lines of `rows`, `header` first, the columns lined up.
  public static func lines(header: [String], _ rows: [[String]]) -> [String] {
    let widths = widths([header] + rows)
    return ([header] + rows).map { line($0, widths: widths) }
  }
}
