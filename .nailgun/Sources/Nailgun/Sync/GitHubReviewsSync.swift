// Syncs the GitHub pull requests awaiting my review to macOS Reminders.
//
// Uses the same filter as ric: open, non-draft pull requests requested from me that nobody
// reviewed yet, excluding the repositories of the `githubIgnoredRepositories` setting, else of
// RIC_IGNORED_REPOSITORIES.
//
// Each reminder note starts with the marker and the pull request URL, which identifies it,
// e.g. "github-review-reminders <https://github.com/o/r/pull/1>". Reminders without the marker
// are never changed. A reminder is
// created when a pull request matches, completed once it no longer matches, and reopened
// when it matches again.
//
// It then syncs the comments mentioning me (`@login`) on the pull requests updated in the last `-mention-days` days
// (7 by default, 0 to skip), see `GitHubMentions`: a reminder per comment, its note starting with
// "github-mention-reminders <comment URL>", created once and completed once I commented on the pull request after it
// or it was closed.
//
// It then syncs my own open pull requests, see `GitHubOwnPullRequests`, unless `-skip-own` is set: a "Merge" reminder
// once approved, an "Address the review" one once reviewed without approval, its note starting with
// "github-pr-reminders <pull request URL> <merge|address>", created once and completed once the pull request is merged
// or closed, or moves on to the other action.
import EventKit
import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit
import NailgunReminders

/// `nailgun sync github-reviews`.
enum GitHubReviewsSync {
  /// The options of `nailgun sync github-reviews`, shown by its `--help`.
  static let options = """
      -clipboard
        \tprint the URLs of the pull requests found for the clipboard history (see ScheduleOutput.clipboardLine)
      -dry-run
        \tprint the changes without applying them (also with the remindersDryRun setting)
      -list string
        \tReminders list (default: the remindersLists setting's github, else default)
      -mention-days int
        \tdays of mentions to remind (default \(GitHubMentions.defaultDays))
      -query string
        \tGitHub search for the pull requests to review (default "\(GitHubReviews.defaultQuery)")
      -skip-own
        \tskip the reminders of my own pull requests
    """

  /// Runs the sync with `arguments`, `-list` (the `remindersLists` setting's `github`, else `default`, when not given),
  /// `-query`, `-mention-days`, `-skip-own`, `-dry-run` (also the `remindersDryRun` setting) and `-clipboard`, printing
  /// the URLs of the pull requests found for the clipboard history (see `ScheduleOutput.clipboardLine`), exiting 1 on
  /// failure.
  static func run(_ arguments: [String]) {
    do {
      try sync(arguments)
    } catch {
      log("\(error)")
      exit(1)
    }
  }

  /// Searches the pull requests to review, plans the Reminders changes and applies them unless `-dry-run` is set.
  static func sync(_ arguments: [String]) throws {
    let options = try Options(arguments, boolean: ["dry-run", "clipboard", "skip-own"])
    let settings = Settings()
    let list = options.value("list", default: settings.remindersList(for: .github))
    let dryRun = options.flag("dry-run") || settings.remindersDryRun
    let query = options.value("query", default: GitHubReviews.defaultQuery)

    let ignored =
      settings.value("githubIgnoredRepositories", as: [String].self)?.joined(separator: ",")
      ?? ProcessInfo.processInfo.environment["RIC_IGNORED_REPOSITORIES"] ?? ""
    let api: GitHubAPI
    let requested: [PullRequest]
    do {
      api = try GitHubClient.api()
      requested = try GitHubReviews.search(api, query: query, ignoredRepositories: ignored)
    } catch {
      throw SyncFailure(message: "failed to search pull requests: \(error)")
    }

    let store: EKEventStore
    let reminders: [ReminderItem]
    do {
      store = try RemindersCommand.authorizedStore()
      reminders = try RemindersCommand.fetch(GitHubReviews.reminderQuery(list: list), store: store)
    } catch {
      throw SyncFailure(message: "failed to read reminders: \(error)")
    }

    let destination = ScheduleOutput.destination(
      list: (try? RemindersCommand.resolveList(list, store: store).title) ?? list, dryRun: dryRun)
    if options.flag("clipboard") {
      for pullRequest in requested {
        print(ScheduleOutput.clipboardLine(url: pullRequest.url, title: pullRequest.title))
      }
    }
    var changes = GitHubReviews.plan(requested: requested, reminders: reminders)
    changes.list = list
    let spaces = SpaceStore(root: SpacesSettings.load().root)
    let updates = GitHubReviews.spaceUpdates(reminders) { url in
      SpaceReview.reference(url).flatMap { SpaceReview.existing($0, in: spaces) }.map { Paths.abbreviate($0.path) }
    }
    changes.update = updates.isEmpty ? nil : updates

    let create = changes.create ?? []
    let complete = changes.complete ?? []
    let reopen = changes.reopen ?? []
    for reminder in create {
      log("create\(destination): \(reminder.title)")
    }
    log(
      "\(requested.count) requested, \(create.count) created, \(complete.count) completed, \(reopen.count) reopened, \(updates.count) space lines updated\(destination)"
    )
    if !dryRun && create.count + complete.count + reopen.count + updates.count > 0 {
      do {
        try RemindersCommand.apply(changes, store: store)
      } catch {
        throw SyncFailure(message: "failed to update reminders: \(error)")
      }
    }

    let days = Int(options.value("mention-days", default: String(GitHubMentions.defaultDays))) ?? 0
    if days > 0 {
      try syncMentions(
        api: api, store: store, list: list, ignored: ignored, days: days, dryRun: dryRun,
        destination: destination)
    }
    if !options.flag("skip-own") {
      try syncOwn(
        api: api, store: store, list: list, ignored: ignored, dryRun: dryRun, destination: destination)
    }
  }

  /// Creates a reminder to merge my approved pull requests and to address the reviews of the others reviewed, and
  /// completes the ones of the pull requests merged, closed or on another action.
  static func syncOwn(
    api: GitHubAPI, store: EKEventStore, list: String, ignored: String, dryRun: Bool, destination: String
  ) throws {
    let pullRequests: [OwnPullRequest]
    do {
      let query = GitHubOwnPullRequests.searchQuery(ignoredRepositories: ignored)
      guard let page = try api.graphql(GitHubOwnPullRequests.query, variables: ["q": query]).first else {
        return
      }
      pullRequests = try GitHubOwnPullRequests.decode(page)
    } catch {
      throw SyncFailure(message: "failed to search my pull requests: \(error)")
    }
    var changes: ReminderChanges
    do {
      let reminders = try RemindersCommand.fetch(GitHubOwnPullRequests.reminderQuery(list: list), store: store)
      changes = GitHubOwnPullRequests.plan(pullRequests: pullRequests, reminders: reminders)
    } catch {
      throw SyncFailure(message: "failed to read the reminders of my pull requests: \(error)")
    }
    changes.list = list
    let create = changes.create ?? []
    let complete = changes.complete ?? []
    for reminder in create {
      log("create\(destination): \(reminder.title)")
    }
    log(
      "\(pullRequests.count) own pull requests, \(create.count) created, \(complete.count) completed\(destination)")
    if dryRun || create.count + complete.count == 0 {
      return
    }
    do {
      try RemindersCommand.apply(changes, store: store)
    } catch {
      throw SyncFailure(message: "failed to update the reminders of my pull requests: \(error)")
    }
  }

  /// Creates a reminder per comment mentioning me on the pull requests updated in the last `days` days, and completes
  /// the ones I replied to or whose pull request was closed.
  static func syncMentions(
    api: GitHubAPI, store: EKEventStore, list: String, ignored: String, days: Int, dryRun: Bool, destination: String
  ) throws {
    let since = Date().addingTimeInterval(-Double(days) * 86400)
    let found: (login: String, pullRequests: [MentioningPullRequest])
    do {
      let query = GitHubMentions.searchQuery(since: since, ignoredRepositories: ignored)
      guard let page = try api.graphql(GitHubMentions.query, variables: ["q": query]).first else {
        return
      }
      found = try GitHubMentions.decode(page)
    } catch {
      throw SyncFailure(message: "failed to search the comments mentioning me: \(error)")
    }
    let mentions = GitHubMentions.mentions(in: found.pullRequests, login: found.login, since: since)
    var changes: ReminderChanges
    do {
      let reminders = try RemindersCommand.fetch(GitHubMentions.reminderQuery(list: list), store: store)
      changes = GitHubMentions.plan(mentions: mentions, reminders: reminders)
    } catch {
      throw SyncFailure(message: "failed to read the mention reminders: \(error)")
    }
    changes.list = list
    let create = changes.create ?? []
    let complete = changes.complete ?? []
    for reminder in create {
      log("create\(destination): \(reminder.title)")
    }
    log("\(mentions.count) mentions, \(create.count) created, \(complete.count) completed\(destination)")
    if dryRun || create.count + complete.count == 0 {
      return
    }
    do {
      try RemindersCommand.apply(changes, store: store)
    } catch {
      throw SyncFailure(message: "failed to update the mention reminders: \(error)")
    }
  }

  /// An error of the sync, logged as is.
  struct SyncFailure: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
  }
}
