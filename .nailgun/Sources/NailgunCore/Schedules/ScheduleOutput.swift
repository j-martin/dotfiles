import Foundation

/// Pure parts of the schedules running `nailgun` subcommands.
public enum ScheduleOutput {
  /// Returns the arguments of `nailgun sync <subcommand>` for the Reminders `list`, without `-list` when empty.
  public static func syncArguments(_ subcommand: String, list: String) -> [String] {
    return ["sync", subcommand] + (list.isEmpty ? [] : ["-list", list])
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
