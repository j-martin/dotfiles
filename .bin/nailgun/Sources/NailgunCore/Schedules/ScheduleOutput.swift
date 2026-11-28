import Foundation

/// Pure parts of the schedules running `nailgun` subcommands.
public enum ScheduleOutput {
  /// Prints the variable after this marker, since an interactive shell may print escape sequences first.
  public static let ignoredRepositoriesMarker = "__RIC_IGNORED_REPOSITORIES__"

  /// Returns the arguments of `nailgun sync <subcommand>` for the Reminders `list`, without `-list` when empty.
  public static func syncArguments(_ subcommand: String, list: String) -> [String] {
    return ["sync", subcommand] + (list.isEmpty ? [] : ["-list", list])
  }

  /// Returns the shell arguments printing `RIC_IGNORED_REPOSITORIES` after the marker.
  public static var ignoredRepositoriesShellArguments: [String] {
    return ["-l", "-i", "-c", "printf \"\\n\(ignoredRepositoriesMarker)%s\\n\" \"${RIC_IGNORED_REPOSITORIES:-}\""]
  }

  /// Returns the value of `RIC_IGNORED_REPOSITORIES` printed by the shell, trimmed, empty when missing.
  public static func ignoredRepositories(fromShellOutput output: String) -> String {
    guard let range = output.range(of: ignoredRepositoriesMarker) else {
      return ""
    }
    let rest = output[range.upperBound...]
    return String(rest.prefix { $0 != "\n" }).trimmingCharacters(in: .whitespaces)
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
