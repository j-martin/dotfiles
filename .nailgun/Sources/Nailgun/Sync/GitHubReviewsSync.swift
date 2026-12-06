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
import EventKit
import Foundation
import MinigunCore
import NailgunCore

/// `nailgun sync github-reviews`.
enum GitHubReviewsSync {
  /// Runs the sync with `arguments`, `-list`, `-query`, `-dry-run` and `-clipboard`, printing the URLs of the pull
  /// requests found for the clipboard history (see `ScheduleOutput.clipboardLine`), exiting 1 on failure.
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
    let options = try Options(arguments, boolean: ["dry-run", "clipboard"])
    let list = options.value("list")
    let query = options.value("query", default: GitHubReviews.defaultQuery)

    let ignored =
      Settings().value("githubIgnoredRepositories", as: [String].self)?.joined(separator: ",")
      ?? ProcessInfo.processInfo.environment["RIC_IGNORED_REPOSITORIES"] ?? ""
    let requested: [PullRequest]
    do {
      requested = try GitHubReviews.search(GitHubClient.api(), query: query, ignoredRepositories: ignored)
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
    let newURLs = Set((changes.create ?? []).compactMap { GitHubReviews.noteURL($0.notes ?? "") })
    for pullRequest in requested where newURLs.contains(pullRequest.url) {
      print(GitHubReviews.newRequestLine(pullRequest))
    }

    let create = changes.create ?? []
    let complete = changes.complete ?? []
    let reopen = changes.reopen ?? []
    for reminder in create {
      log("create: \(reminder.title)")
    }
    log(
      "\(requested.count) requested, \(create.count) created, \(complete.count) completed, \(reopen.count) reopened, \(updates.count) space lines updated"
    )
    if options.flag("dry-run") || create.count + complete.count + reopen.count + updates.count == 0 {
      return
    }
    do {
      try RemindersCommand.apply(changes, store: store)
    } catch {
      throw SyncFailure(message: "failed to update reminders: \(error)")
    }
  }

  /// An error of the sync, logged as is.
  struct SyncFailure: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
  }
}
