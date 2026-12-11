import Foundation

/// What adds reminders, each to its own list when the `remindersLists` setting names one, else to the `remindersList`
/// one.
public enum RemindersSource: String, CaseIterable, Sendable {
  /// `nailgun sync github-reviews`: the PRs to review, the mentions and my own PRs.
  case github
  /// `nailgun sync jira`.
  case jira
  /// The Slack to-dos.
  case slack
  /// The spaces woken up (`space woken`).
  case spaces

  /// Returns its list: its own in `lists` (the `remindersLists` setting, by source) when set, else `fallback` (the
  /// `remindersList` setting).
  public func list(in lists: [String: String], fallback: String) -> String {
    let own = lists[rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return own.isEmpty ? fallback : own
  }
}
