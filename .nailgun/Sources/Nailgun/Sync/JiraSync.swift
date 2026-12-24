// Syncs the Jira issues matching a JQL query to macOS Reminders.
//
// By default, the unresolved issues assigned to me, except those in Inbox or Backlog not updated in
// the last 2 weeks. Jira is queried with the REST API using the "url"
// (e.g. https://example.atlassian.net), "username" and "password" (API token) entries of the "jira"
// keyring service, e.g. `keyring get jira password`.
//
// Each reminder note starts with the marker and the issue URL, which identifies it,
// e.g. "jira-reminders <https://example.atlassian.net/browse/ABC-1>". Reminders without the
// marker are never changed. A reminder is created when an issue matches, completed once it no
// longer matches, and reopened when it matches again. Its title, which includes the Jira status,
// is updated when the issue changes.
//
// The issues in a status of the `atlassian.ignoredStatuses` setting (e.g. `[Backlog, Blocked]`) are left out, as if they
// did not match.
//
// Reminders completed because their issue no longer matches get a note line, see autoCompleted.
// A matching issue whose reminders are all completed without that line is transitioned to Done,
// and one whose open reminder title ends with a standalone "p" is transitioned to In Progress.
import EventKit
import Foundation
import NailgunCore
import NailgunKit
import NailgunReminders

/// `nailgun sync jira`.
enum JiraSync {
  /// The options of `nailgun sync jira`, shown by its `--help`.
  static let options = """
      -clipboard
        \tprint the URLs of the matching issues for the clipboard history (see ScheduleOutput.clipboardLine)
      -dry-run
        \tprint the changes without applying them (also with the remindersDryRun setting)
      -jql string
        \tJQL query for the issues to remind (default "\(JiraReminders.defaultJQL)")
      -list string
        \tReminders list (default: the remindersLists setting's jira, else default, else the account's default list)
    """

  /// Runs the sync with `arguments`, logging the error and exiting with 1 when it fails.
  static func run(_ arguments: [String]) {
    do {
      try sync(arguments)
    } catch {
      log("\(error)")
      exit(1)
    }
  }

  /// Returns the options parsed from `arguments`, exiting with 2 on unknown or invalid ones like Go's `flag` package.
  static func parseOptions(_ arguments: [String]) -> Options {
    if arguments.contains(where: { ["-h", "-help", "--h", "--help"].contains($0) }) {
      print(NailgunCLI.usage(["sync", "jira"]))
      exit(0)
    }
    let options: Options
    do {
      options = try Options(arguments, boolean: ["dry-run", "clipboard"])
    } catch {
      fail("\(error)\n\n" + NailgunCLI.usage(["sync", "jira"]), code: 2)
    }
    if let unknown = Set(options.values.keys).union(options.flags).subtracting(["list", "jql", "dry-run", "clipboard"])
      .first
    {
      fail("flag provided but not defined: -\(unknown)\n\n" + NailgunCLI.usage(["sync", "jira"]), code: 2)
    }
    return options
  }

  /// Logs `message` like Go's `log`, which adds no line feed when it already ends with one, e.g. a Jira summary.
  static func logLine(_ message: String) {
    log(message.hasSuffix("\n") ? String(message.dropLast()) : message)
  }

  /// Syncs the issues to the reminders, throwing the transition and update errors together.
  static func sync(_ arguments: [String]) throws {
    let options = parseOptions(arguments)
    let settings = Settings()
    let list = options.value("list", default: settings.remindersList(for: .jira))
    let jql = options.value("jql", default: JiraReminders.defaultJQL)
    let dryRun = options.flag("dry-run") || settings.remindersDryRun

    let atlassian = settings.value("atlassian", as: AtlassianSettings.self)
    guard let atlassian, atlassian.isConfigured else {
      log("atlassian.url is not set; skipping Jira sync")
      return
    }
    let client = try JiraClient.fromKeyring(
      get: { try Keyring.get(service: $0, account: $1) },
      send: { try HTTP.request($0, $1, headers: $2, json: $3) })
    let ignored = atlassian.ignoredStatuses
    var issues: [JiraIssue]
    do {
      issues = JiraReminders.withoutIgnored(try client.search(jql), statuses: ignored)
    } catch {
      throw JiraError("failed to search issues: \(error)")
    }

    let store: EKEventStore
    let reminders: [ReminderItem]
    do {
      store = try RemindersCommand.authorizedStore()
      reminders = try RemindersCommand.fetch(JiraReminders.query(list: list), store: store)
    } catch {
      throw JiraError("failed to read reminders: \(error)")
    }

    let destination = ScheduleOutput.destination(
      list: (try? RemindersCommand.resolveList(list, store: store).title) ?? list, dryRun: dryRun)
    let requests = JiraReminders.planTransitions(baseURL: client.baseURL, issues: issues, reminders: reminders)
    var errors: [String] = []
    for request in requests {
      log("transition: \(JiraReminders.issueURL(baseURL: client.baseURL, key: request.key)) to \(request.target)")
      if dryRun {
        continue
      }
      do {
        try client.transition(request.key, to: request.target)
      } catch {
        errors.append("failed to transition \(request.key) to \(request.target): \(error)")
      }
    }
    if !requests.isEmpty && !dryRun {
      do {
        issues = JiraReminders.withoutIgnored(try client.search(jql), statuses: ignored)
      } catch {
        throw JiraError("failed to search issues after the transitions: \(error)")
      }
    }

    if options.flag("clipboard") {
      for issue in issues {
        let url = JiraReminders.issueURL(baseURL: client.baseURL, key: issue.key)
        print(ScheduleOutput.clipboardLine(url: url, title: "\(issue.key) \(issue.summary)"))
      }
    }
    let plan = JiraReminders.plan(baseURL: client.baseURL, issues: issues, reminders: reminders)
    for created in plan.create {
      logLine("create\(destination): \(created.url) \(created.title)")
    }
    for renamed in plan.rename {
      logLine("rename: \(renamed.url) \(renamed.title)")
    }
    log(
      "\(issues.count) matching, \(plan.create.count) created, \(plan.complete.count) completed, "
        + "\(plan.reopen.count) reopened, \(plan.rename.count) renamed\(destination)")
    if !dryRun && !plan.isEmpty {
      do {
        try RemindersCommand.apply(plan.changes(list: list), store: store)
      } catch {
        errors.append("failed to update reminders: \(error)")
      }
    }
    if !errors.isEmpty {
      throw JiraError(errors.joined(separator: "\n"))
    }
  }
}
