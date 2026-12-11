import Foundation
import NailgunCore

extension Settings {
  /// The Reminders list the modules use, empty for the default list, or the `Work` one without a default list. Lists
  /// inside a list group can be named too.
  var remindersList: String {
    return value("remindersList", as: String.self) ?? ""
  }

  /// The Reminders list `source` adds to: its own in the `remindersLists` setting (by source, e.g. `jira: Tickets`),
  /// else `remindersList`.
  func remindersList(for source: RemindersSource) -> String {
    return source.list(in: value("remindersLists", as: [String: String].self) ?? [:], fallback: remindersList)
  }
}

/// Reads and changes Reminders in-process with `RemindersCommand`'s EventKit code, on a background queue since
/// fetching blocks, and calls back on the main queue.
enum RemindersStore {
  private static let queue = DispatchQueue(label: "nailgun.reminders")

  /// Calls `completion` with the reminders of `list` whose notes start with `prefix`.
  static func fetch(list: String, prefix: String, completion: @escaping (Result<[ReminderItem], Error>) -> Void) {
    run(completion) {
      let query = try JSONDecoder().decode(
        ReminderQuery.self, from: JSONSerialization.data(withJSONObject: ["list": list, "prefix": prefix]))
      return try RemindersCommand.fetch(query, store: try RemindersCommand.authorizedStore())
    }
  }

  /// Applies `changes`, then calls `completion`.
  static func apply(_ changes: ReminderChanges, completion: @escaping (Result<Void, Error>) -> Void) {
    run(completion) {
      try RemindersCommand.apply(changes, store: try RemindersCommand.authorizedStore())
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
