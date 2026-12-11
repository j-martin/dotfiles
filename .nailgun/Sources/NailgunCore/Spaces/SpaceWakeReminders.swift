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

  /// Returns a reminder per space of `json`, titled with its name and why it woke, its links (e.g. the PRs merged) then
  /// its path in the notes, its first link its URL; nil when `json` is not that output.
  public static func reminders(fromJSON json: String) -> [NewReminder]? {
    guard let woken = try? JSONDecoder().decode([Woken].self, from: Data(json.utf8)) else {
      return nil
    }
    return woken.map { space in
      let links = space.links ?? []
      return NewReminder(
        title: "⏰ \(space.name): \(space.reason)", notes: (links + [space.path]).joined(separator: "\n"),
        url: links.first)
    }
  }
}
