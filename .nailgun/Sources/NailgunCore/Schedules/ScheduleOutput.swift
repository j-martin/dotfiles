import Foundation

/// Pure parts of the schedules running `nailgun` subcommands.
public enum ScheduleOutput {
  /// Starts the lines of a sync's output naming a link to add to the clipboard history, see `clipboardLine`.
  static let clipboardMarker = "clipboard-url"

  /// A link a sync found, e.g. a Jira issue or a pull request, to add to the clipboard history.
  public struct Link: Equatable, Sendable {
    public var url: String
    public var title: String

    public init(url: String, title: String) {
      self.url = url
      self.title = title
    }
  }

  /// Returns the arguments of `nailgun sync <subcommand>` for the Reminders `list`, without `-list` when empty, with
  /// `-clipboard` so it prints the links it finds for the clipboard history, and `-dry-run` when `dryRun`.
  public static func syncArguments(_ subcommand: String, list: String, dryRun: Bool = false) -> [String] {
    return ["sync", subcommand, "-clipboard"] + (list.isEmpty ? [] : ["-list", list]) + (dryRun ? ["-dry-run"] : [])
  }

  /// Returns where a sync's changes go, for its log lines: ` in <list>` (`the default list` when empty), then
  /// ` (dry run)` when `dryRun`.
  public static func destination(list: String, dryRun: Bool) -> String {
    return " in \(list.isEmpty ? "the default list" : list)" + (dryRun ? " (dry run)" : "")
  }

  /// Returns the line a sync run with `-clipboard` prints for a link it found, its tabs and line breaks as spaces.
  public static func clipboardLine(url: String, title: String) -> String {
    let clean = { (text: String) in text.replacing(/[\t\r\n]+/, with: " ") }
    return [clipboardMarker, clean(url), clean(title)].joined(separator: "\t")
  }

  /// Splits a sync's `output` into the links of its `clipboardLine`s, in order, and the rest, logged.
  public static func links(in output: String) -> (links: [Link], rest: String) {
    var links: [Link] = []
    var rest: [Substring] = []
    for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
      let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
      if fields.count == 3, fields[0] == clipboardMarker, !fields[1].isEmpty {
        links.append(Link(url: String(fields[1]), title: String(fields[2])))
      } else {
        rest.append(line)
      }
    }
    return (links, rest.joined(separator: "\n"))
  }

  /// Returns `output` without its trailing whitespace, for the logs.
  public static func trimmed(_ output: String) -> String {
    return String(output.reversed().drop { $0.isWhitespace }.reversed())
  }

  /// Returns whether `names` has a YAML snippet file, not hidden.
  public static func hasSnippetFiles(_ names: [String]) -> Bool {
    return names.contains { !$0.hasPrefix(".") && $0.hasSuffix(".yaml") }
  }
}
