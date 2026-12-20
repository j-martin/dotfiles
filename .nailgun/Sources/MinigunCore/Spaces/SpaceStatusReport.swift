import Foundation

/// A row of `space status`: how far a space's tasks and PRs are, and what to do next.
public struct SpaceStatusRow: Codable, Equatable, Sendable {
  public var directory: String
  public var path: String
  public var tasks: Int
  public var tasksDone: Int
  public var prsMerged: Int
  public var prsClosed: Int
  public var prsOpen: Int
  /// Its mark in the pickers, e.g. `done`, nil while active.
  public var status: String?
  public var suggestion: String?
}

/// The table of `space status`, see `SpaceStatusRow`.
public enum SpaceStatusReport {
  /// Returns the row of `space`, whose status is `status` and which can be closed when `closable`: removing it once
  /// closable, moving its tickets to Done once its PRs are all merged or closed, merging its PRs once its tasks are done.
  public static func row(_ space: Space, status: SpaceStatus, closable: Bool) -> SpaceStatusRow {
    let prs = space.config.prs
    let tasks = space.config.tasks
    let open = prs.filter(SpaceMerge.isOpen).count
    let tasksDone = tasks.filter(\.isDone).count
    let suggestion: String?
    if closable {
      suggestion = "remove it: space rm \(space.directory)"
    } else if !prs.isEmpty, open == 0, tasksDone < tasks.count {
      suggestion = "move its tickets to Done: space rm \(space.directory) offers it"
    } else if open > 0, !tasks.isEmpty, tasksDone == tasks.count {
      suggestion = "merge its PRs: space merge \(space.directory)"
    } else {
      suggestion = nil
    }
    return SpaceStatusRow(
      directory: space.directory, path: space.path, tasks: tasks.count, tasksDone: tasksDone,
      prsMerged: prs.filter { $0.state == "merged" }.count, prsClosed: prs.filter { $0.state == "closed" }.count,
      prsOpen: open, status: status.mark, suggestion: suggestion)
  }

  /// The headers of the table's columns.
  static let headers = ["SPACE", "TASKS", "PRS", "STATUS", "NEXT"]

  /// Returns the cells of `row`, in the order of `headers`.
  static func cells(_ row: SpaceStatusRow) -> [String] {
    let tasks = row.tasks == 0 ? "-" : "\(row.tasksDone)/\(row.tasks) done"
    let counts = [(row.prsMerged, "merged"), (row.prsClosed, "closed"), (row.prsOpen, "open")]
      .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
    return [
      row.directory, tasks, counts.isEmpty ? "-" : counts.joined(separator: ", "), row.status ?? "",
      row.suggestion ?? "",
    ]
  }

  /// Returns the lines of the table of `rows`, a header line first, the columns padded to line up.
  public static func table(_ rows: [SpaceStatusRow]) -> [String] {
    let lines = [headers] + rows.map(cells)
    let widths = headers.indices.map { column in lines.map { $0[column].count }.max() ?? 0 }
    return lines.map { cells in
      cells.enumerated().map { column, cell in
        column == cells.count - 1 ? cell : cell.padding(toLength: widths[column], withPad: " ", startingAt: 0)
      }.joined(separator: "  ").trimmingCharacters(in: .whitespaces)
    }
  }

  /// Returns the one line of `row` in a picker: its cells but the directory, after it, those empty left out.
  public static func label(_ row: SpaceStatusRow) -> String {
    let cells = cells(row)
    return cells[0] + "  ·  " + cells.dropFirst().filter { !$0.isEmpty && $0 != "-" }.joined(separator: "  ·  ")
  }
}
