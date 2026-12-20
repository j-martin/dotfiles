import Foundation

/// The reminders of the spaces the sync woke (a snooze ending, or its last PR merged while a ticket is open), read from
/// `space woken --json`.
public enum SpaceWakeReminders {
  struct Woken: Decodable {
    var path: String
    var name: String
    var reason: String
    var links: [String]?
  }

  /// What their titles start with.
  static let titlePrefix = "⏰ "

  /// Returns a reminder per space of `json`, titled with its name and why it woke, its links (e.g. the PRs merged) then
  /// its path in the notes, its first link its URL; nil when `json` is not that output.
  public static func reminders(fromJSON json: String) -> [NewReminder]? {
    guard let woken = try? JSONDecoder().decode([Woken].self, from: Data(json.utf8)) else {
      return nil
    }
    return woken.map { space in
      let links = space.links ?? []
      return NewReminder(
        title: "\(titlePrefix)\(space.name): \(space.reason)", notes: (links + [space.path]).joined(separator: "\n"),
        url: links.first)
    }
  }

  /// Returns the reminders of `items` to complete: the open ones of a woken space (titled so, its path the last line of
  /// their notes) whose directory is gone, `exists` telling which are there, the space having been removed.
  public static func ofRemovedSpaces(_ items: [ReminderItem], exists: (String) -> Bool) -> [ReminderUpdate] {
    return items.filter { item in
      guard !item.completed, item.name.hasPrefix(titlePrefix),
        let path = item.body.split(separator: "\n").last.map(String.init), path.hasPrefix("/")
      else {
        return false
      }
      return !exists(path)
    }
    .map { ReminderUpdate(id: $0.id) }
  }
}
