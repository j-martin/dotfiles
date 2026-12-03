import Foundation

/// Unlocked time per day, from the login, unlock, lock, logout, sleep and shutdown events that `ActivityModule` logs.
public enum ActivityHours {
  /// Logger of the activity events in the JSON Lines log.
  public static let logger = "activity"

  /// Event types that end an unlocked session. Sleep and shutdown are included because macOS does not always emit a
  /// lock event before the system goes to sleep.
  static let sessionEndTypes: Set<String> = ["lock", "logout", "sleep", "shutdown"]
  /// Event types that start an unlocked session: logging in, e.g. after a restart, emits no unlock.
  static let sessionStartTypes: Set<String> = ["unlock", "login"]

  /// A lock, unlock, sleep or shutdown event.
  public struct Event: Equatable, Sendable {
    public var type: String
    public var date: Date

    public init(type: String, date: Date) {
      self.type = type
      self.date = date
    }
  }

  /// Unlocked time of the day starting at `day`.
  public struct Day: Equatable, Sendable {
    public var day: Date
    public var seconds: TimeInterval
  }

  /// Raised for a log line that is not a JSON object with a valid timestamp.
  public struct ParseError: Error, Equatable, CustomStringConvertible {
    public var line: Int

    public var description: String { "line \(line): not a JSON log entry" }
  }

  /// Returns the activity events of the JSON Lines `text`, skipping blank lines and other entries.
  public static func parse(_ text: String) throws -> [Event] {
    var events: [Event] = []
    for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty {
        continue
      }
      guard let object = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any] else {
        throw ParseError(line: index + 1)
      }
      guard object["logger"] as? String == logger, let type = object["type"] as? String,
        sessionStartTypes.contains(type) || sessionEndTypes.contains(type)
      else {
        continue
      }
      guard let timestamp = object["timestamp"] as? String, let date = parseDate(timestamp) else {
        throw ParseError(line: index + 1)
      }
      events.append(Event(type: type, date: date))
    }
    return events
  }

  /// Returns the unlocked time of each of the last `days` days of `calendar` ending on `now`, oldest first. An unlock
  /// or login without a following session end counts as unlocked until `now`. `events` must be sorted by date.
  public static func sumUnlocked(_ events: [Event], now: Date, days: Int, calendar: Calendar = .current) -> [Day] {
    let today = calendar.startOfDay(for: now)
    var totals = (0..<days).map { offset in
      Day(day: calendar.date(byAdding: .day, value: offset - days + 1, to: today)!, seconds: 0)
    }
    var unlockedAt: Date?
    for event in events {
      if sessionStartTypes.contains(event.type) {
        unlockedAt = unlockedAt ?? event.date
      } else if sessionEndTypes.contains(event.type), let start = unlockedAt {
        add(start..<max(start, event.date), to: &totals, calendar: calendar)
        unlockedAt = nil
      }
    }
    if let start = unlockedAt {
      add(start..<max(start, now), to: &totals, calendar: calendar)
    }
    return totals
  }

  /// Returns the latest login of `user` on the console among the `utmpx` login records, as `(user, line, date)`,
  /// nil without one.
  public static func consoleLogin(user: String, records: [(user: String, line: String, date: Date)]) -> Date? {
    return records.filter { $0.user == user && $0.line == "console" }.map(\.date).max()
  }

  /// Returns `seconds` rounded to the minute as hours and minutes, e.g. ` 2h05m`.
  public static func format(_ seconds: TimeInterval) -> String {
    let minutes = Int((seconds / 60).rounded())
    let hours = String(minutes / 60).leftPadded(to: 2)
    let rest = String(minutes % 60).leftPadded(to: 2, with: "0")
    return "\(hours)h\(rest)m"
  }

  private static func add(_ interval: Range<Date>, to totals: inout [Day], calendar: Calendar) {
    for index in totals.indices {
      let dayStart = totals[index].day
      let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
      let overlapStart = max(interval.lowerBound, dayStart)
      let overlapEnd = min(interval.upperBound, dayEnd)
      if overlapEnd > overlapStart {
        totals[index].seconds += overlapEnd.timeIntervalSince(overlapStart)
      }
    }
  }

  private static func parseDate(_ timestamp: String) -> Date? {
    if let date = try? Date(timestamp, strategy: .iso8601) {
      return date
    }
    return try? Date(timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  }
}

extension String {
  fileprivate func leftPadded(to length: Int, with pad: Character = " ") -> String {
    return String(repeating: pad, count: max(0, length - count)) + self
  }
}
