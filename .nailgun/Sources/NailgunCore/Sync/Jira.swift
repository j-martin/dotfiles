import Foundation
import NailgunFoundation

/// A transition of an issue requested from its reminders.
public struct JiraTransitionRequest: Equatable, Sendable {
  public var key: String
  public var target: String

  public init(key: String, target: String) {
    self.key = key
    self.target = target
  }
}

/// The reminder changes planned for the issues, the created and renamed ones keeping their issue URL for the logs.
public struct JiraReminderPlan: Equatable, Sendable {
  /// A reminder to create for an issue.
  public struct Created: Equatable, Sendable {
    public var title: String
    public var notes: String
    public var url: String

    public init(title: String, notes: String, url: String) {
      self.title = title
      self.notes = notes
      self.url = url
    }
  }

  /// A reminder to rename for an issue.
  public struct Renamed: Equatable, Sendable {
    public var id: String
    public var title: String
    public var url: String

    public init(id: String, title: String, url: String) {
      self.id = id
      self.title = title
      self.url = url
    }
  }

  public var create: [Created] = []
  /// Reminders to complete, with their new notes.
  public var complete: [ReminderUpdate] = []
  /// Reminders to reopen, with their new notes.
  public var reopen: [ReminderUpdate] = []
  public var rename: [Renamed] = []

  /// Returns whether there is nothing to change.
  public var isEmpty: Bool {
    return create.isEmpty && complete.isEmpty && reopen.isEmpty && rename.isEmpty
  }

  /// Returns the changes to apply to the reminders of `list`.
  public func changes(list: String) -> ReminderChanges {
    return ReminderChanges(
      list: list, create: create.map { NewReminder(title: $0.title, notes: $0.notes) }, complete: complete,
      reopen: reopen, rename: rename.map { ReminderUpdate(id: $0.id, title: $0.title) })
  }
}

/// Plans the sync of Jira issues to reminders, see `nailgun sync jira`.
///
/// Each reminder note starts with the marker and the issue URL, which identifies it, e.g.
/// `jira-reminders <https://example.atlassian.net/browse/ABC-1>`. Reminders without the marker are never changed.
public enum JiraReminders {
  public static let marker = "jira-reminders"
  /// Note line telling apart the reminders completed by the sync from those completed by me.
  public static let autoCompleted = marker + ": completed as the issue no longer matches"
  public static let statusDone = "Done"
  public static let statusInProgress = "In Progress"
  /// Suffix of a reminder title requesting to move its issue to In Progress.
  public static let inProgressSuffix = " p"
  /// Ends the title of its reminders: Reminders turns hashtags in titles into tags, not those in notes.
  public static let tag = "#jira"
  /// Reminders list used when no list is given and there is no default list, see `nailgun reminders`.
  public static let fallbackList = "Work"
  /// The unresolved issues assigned to me, except those in Inbox or Backlog not updated in the last 2 weeks.
  public static let defaultJQL =
    "assignee = currentUser() AND statusCategory != Done AND (status NOT IN (Inbox, Backlog) OR updated >= -2w)"

  /// Returns `issues` without those in one of the `ignored` statuses (the `atlassian.ignoredStatuses` setting), case and
  /// surrounding spaces ignored: their reminders are completed as for an issue no longer matching.
  public static func withoutIgnored(_ issues: [JiraIssue], statuses ignored: [String]) -> [JiraIssue] {
    let normalize = { (status: String) in status.trimmingCharacters(in: .whitespaces).lowercased() }
    let skipped = Set(ignored.map(normalize).filter { !$0.isEmpty })
    return issues.filter { !skipped.contains(normalize($0.status)) }
  }

  /// Returns the query of the reminders the sync manages in `list`, the default list when empty.
  public static func query(list: String) -> ReminderQuery {
    return ReminderQuery(list: list, prefix: marker + " <")
  }

  /// Returns the transitions requested from the reminders of the matching issues: Done when all their reminders were
  /// completed by me, In Progress when an open reminder title ends with the in progress suffix.
  public static func planTransitions(
    baseURL: String, issues: [JiraIssue], reminders: [ReminderItem]
  ) -> [JiraTransitionRequest] {
    let byURL = remindersByURL(reminders)
    var requests: [JiraTransitionRequest] = []
    for issue in issues {
      guard let existing = byURL[issueURL(baseURL: baseURL, key: issue.key)], let first = existing.first else {
        continue
      }
      guard let open = existing.first(where: { !$0.completed }) else {
        if !isAutoCompleted(first.body) {
          requests.append(JiraTransitionRequest(key: issue.key, target: statusDone))
        }
        continue
      }
      if open.name.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(inProgressSuffix)
        && issue.status.lowercased() != statusInProgress.lowercased()
      {
        requests.append(JiraTransitionRequest(key: issue.key, target: statusInProgress))
      }
    }
    return requests
  }

  /// Returns the reminders to create, reopen or rename for the matching issues, and to complete for the issues no longer
  /// matching. The completed reminders of matching issues are reopened only when completed by the sync, the others are
  /// left to `planTransitions`.
  public static func plan(baseURL: String, issues: [JiraIssue], reminders: [ReminderItem]) -> JiraReminderPlan {
    let byURL = remindersByURL(reminders)
    var plan = JiraReminderPlan()
    var matching: Set<String> = []
    for issue in issues {
      let url = issueURL(baseURL: baseURL, key: issue.key)
      matching.insert(url)
      let title = reminderTitle(issue)
      guard let existing = byURL[url], let first = existing.first else {
        plan.create.append(.init(title: title, notes: "\(marker) <\(url)>", url: url))
        continue
      }
      var target = first
      if let open = existing.first(where: { !$0.completed }) {
        target = open
      } else {
        guard isAutoCompleted(first.body) else {
          continue
        }
        plan.reopen.append(ReminderUpdate(id: first.id, notes: withoutAutoCompleted(first.body)))
      }
      if target.name != title {
        plan.rename.append(.init(id: target.id, title: title, url: url))
      }
    }
    for reminder in reminders where !reminder.completed {
      guard let url = noteURL(reminder.body), !matching.contains(url) else {
        continue
      }
      plan.complete.append(ReminderUpdate(id: reminder.id, notes: withAutoCompleted(reminder.body)))
    }
    return plan
  }

  /// Returns the reminders grouped by the issue URL of their note, ignoring those without one.
  static func remindersByURL(_ reminders: [ReminderItem]) -> [String: [ReminderItem]] {
    var byURL: [String: [ReminderItem]] = [:]
    for reminder in reminders {
      if let url = noteURL(reminder.body) {
        byURL[url, default: []].append(reminder)
      }
    }
    return byURL
  }

  /// Returns the lines of `body`, without their line breaks.
  private static func lines(_ body: String) -> [Substring] {
    return body.split(separator: "\n", omittingEmptySubsequences: false)
  }

  /// Returns whether the note says the reminder was completed by the sync.
  public static func isAutoCompleted(_ body: String) -> Bool {
    return lines(body).contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == autoCompleted }
  }

  /// Returns the note with the auto completed line appended.
  public static func withAutoCompleted(_ body: String) -> String {
    if isAutoCompleted(body) {
      return body
    }
    return trimmingTrailingNewlines(body) + "\n\n" + autoCompleted
  }

  /// Returns the note without the auto completed line.
  public static func withoutAutoCompleted(_ body: String) -> String {
    let kept = lines(body).filter { $0.trimmingCharacters(in: .whitespacesAndNewlines) != autoCompleted }
    return trimmingTrailingNewlines(kept.joined(separator: "\n"))
  }

  /// Returns `text` without its trailing line feeds.
  private static func trimmingTrailingNewlines(_ text: String) -> String {
    var text = Substring(text)
    while text.last == "\n" {
      text.removeLast()
    }
    return String(text)
  }

  /// Returns the browse URL of the issue.
  public static func issueURL(baseURL: String, key: String) -> String {
    return trimmingTrailingSlashes(baseURL) + "/browse/" + key
  }

  /// Returns `url` without its trailing slashes.
  static func trimmingTrailingSlashes(_ url: String) -> String {
    return JiraClient.trimmingTrailingSlashes(url)
  }

  /// Returns the issue URL following the marker on the first line of the note, or nil when there is none.
  public static func noteURL(_ body: String) -> String? {
    let line = (lines(body).first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = /jira-reminders <(https:\/\/\S+\/browse\/[A-Z][A-Z0-9_]*-[0-9]+)>/
    guard let match = line.wholeMatch(of: pattern) else {
      return nil
    }
    return String(match.1)
  }

  /// Returns the reminder title of the issue, including its status.
  public static func reminderTitle(_ issue: JiraIssue) -> String {
    return "🎫 \(issue.key) [\(issue.status)]: \(issue.summary) \(tag)"
  }

  /// Returns the transition leading to the `target` status, or nil when there is none. For Done, falls back to any
  /// transition leading to a status of the done category.
  public static func pickTransition(_ transitions: [JiraTransition], target: String) -> JiraTransition? {
    return JiraClient.pickTransition(transitions, target: target)
  }
}
