import Foundation

/// What adds reminders, each to its own list when the `remindersLists` setting names one, else to its `default` one.
public enum RemindersSource: String, CaseIterable, Sendable {
  /// `nailgun sync github-reviews`: the PRs to review, the mentions and my own PRs.
  case github
  /// `nailgun sync jira`.
  case jira
  /// The Slack to-dos.
  case slack
  /// The spaces woken up (`space woken`).
  case spaces

  /// The key of `remindersLists` naming the list of every source without its own.
  public static let defaultKey = "default"

  /// Returns its list: its own in `lists` (the `remindersLists` setting, by source) when set, else `fallback` (its
  /// `default` one).
  public func list(in lists: [String: String], fallback: String) -> String {
    let own = Self.named(rawValue, in: lists)
    return own.isEmpty ? fallback : own
  }

  /// Returns the list `lists` names for `key`, empty when none.
  public static func named(_ key: String, in lists: [String: String]) -> String {
    return lists[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
  }
}
