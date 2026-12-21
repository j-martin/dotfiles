import Foundation
import NailgunCore
import NailgunKit

extension Settings {
  /// The lists of the `remindersLists` setting, by source (e.g. `jira: Tickets`) and `default`.
  private var remindersLists: [String: String] {
    return value("remindersLists", as: [String: String].self) ?? [:]
  }

  /// The Reminders list the modules use: `remindersLists`' `default` one, else the older `remindersList` setting, empty
  /// for the default list, or the `Work` one without a default list. Lists inside a list group can be named too.
  package var remindersList: String {
    let named = RemindersSource.named(RemindersSource.defaultKey, in: remindersLists)
    return named.isEmpty ? value("remindersList", as: String.self) ?? "" : named
  }

  /// Whether the automatic reminder changes (the GitHub, Jira and Slack syncs, the spaces' reminders) are only logged,
  /// with the list they would go to: the `remindersDryRun` setting.
  package var remindersDryRun: Bool {
    return value("remindersDryRun", as: Bool.self) ?? false
  }

  /// The Reminders list `source` adds to: its own in the `remindersLists` setting, else the `default` one.
  package func remindersList(for source: RemindersSource) -> String {
    return source.list(in: remindersLists, fallback: remindersList)
  }
}

/// Reads and changes Reminders in-process with `RemindersCommand`'s EventKit code, on a background queue since
/// fetching blocks, and calls back on the main queue.
package enum RemindersStore {
  private static let queue = DispatchQueue(label: "nailgun.reminders")

  /// Calls `completion` with the reminders of `list` whose notes start with `prefix`.
  package static func fetch(list: String, prefix: String, completion: @escaping (Result<[ReminderItem], Error>) -> Void)
  {
    run(completion) {
      let query = try JSONDecoder().decode(
        ReminderQuery.self, from: JSONSerialization.data(withJSONObject: ["list": list, "prefix": prefix]))
      return try RemindersCommand.fetch(query, store: try RemindersCommand.authorizedStore())
    }
  }

  /// Applies `changes`, then calls `completion`.
  package static func apply(_ changes: ReminderChanges, completion: @escaping (Result<Void, Error>) -> Void) {
    run(completion) {
      try RemindersCommand.apply(changes, store: try RemindersCommand.authorizedStore())
    }
  }

  /// Adds `reminder` to `list` with the image file `image` attached, through the `Nailgun Reminders` shortcut
  /// (`ReminderImages`), then sets its due date, which the shortcut does not take: on the reminder of that title the
  /// shortcut added to `list`.
  static func add(
    _ reminder: NewReminder, image: String, list: String, completion: @escaping (Result<Void, Error>) -> Void
  ) {
    run(completion) {
      let store = try RemindersCommand.authorizedStore()
      let query = ReminderQuery(list: list)
      let titled = { try RemindersCommand.fetch(query, store: store).filter { $0.name == reminder.title }.map(\.id) }
      let before = Set(try titled())
      try ReminderImages.add(title: reminder.title, notes: reminder.notes, list: list, image: image)
      guard let due = reminder.due else {
        return
      }
      store.refreshSourcesIfNecessary()
      guard let added = try titled().first(where: { !before.contains($0) }) else {
        throw ImageReminderNotFound(title: reminder.title, list: list)
      }
      try RemindersCommand.apply(
        ReminderChanges(list: list, update: [ReminderUpdate(id: added, due: due, alarm: reminder.alarm)]), store: store)
    }
  }

  struct ImageReminderNotFound: Error, CustomStringConvertible {
    let title: String
    let list: String
    var description: String {
      return "the reminder \(title) the shortcut added to \(list) is not found, its due date not set"
    }
  }

  /// Calls `completion` with the names of the lists, the one `preferred` resolves to first.
  static func lists(preferred: String, completion: @escaping (Result<[String], Error>) -> Void) {
    run(completion) {
      try RemindersCommand.lists(store: try RemindersCommand.authorizedStore(), preferred: preferred)
    }
  }

  /// Resets the Reminders approval of `bundleID`, so a stale one from an earlier signature stops denying access, then
  /// asks for it again and calls `completion`.
  static func resetAccess(bundleID: String, completion: @escaping (Result<Void, Error>) -> Void) {
    run(completion) {
      try Shell.run("tccutil", ["reset", "Reminders", bundleID])
      _ = try RemindersCommand.authorizedStore()
    }
  }

  private static func run<T>(_ completion: @escaping (Result<T, Error>) -> Void, _ work: @escaping () throws -> T) {
    queue.async {
      let result = Result { try work() }
      DispatchQueue.main.async {
        completion(result)
      }
    }
  }
}
