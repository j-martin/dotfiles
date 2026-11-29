import Foundation

/// A cron expression, `minute hour day-of-month month day-of-week`, matched in a calendar's time zone. Each field is
/// `*`, a number, a range `a-b`, a step `*/n` or `a-b/n`, or a comma separated list of those; months and days of week
/// also take names (`jan`, `mon`), Sunday being 0 or 7. As in cron, when both day fields are restricted, a day matching
/// either runs.
public struct CronExpression: Equatable, Sendable {
  public struct ParseError: Error, Equatable, CustomStringConvertible {
    public var description: String
  }

  let minutes: Set<Int>
  let hours: Set<Int>
  let days: Set<Int>
  let months: Set<Int>
  let weekdays: Set<Int>
  /// Whether the day fields were restricted, deciding between `and` and `or` of the two.
  let daysRestricted: Bool
  let weekdaysRestricted: Bool

  private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
  private static let weekdayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

  /// Parses `text`, throwing on a malformed field.
  public init(_ text: String) throws {
    let fields = text.split(whereSeparator: \.isWhitespace).map(String.init)
    guard fields.count == 5 else {
      throw ParseError(description: "a cron expression has 5 fields, not \(fields.count): \(text)")
    }
    minutes = try Self.field(fields[0], range: 0...59, names: [])
    hours = try Self.field(fields[1], range: 0...23, names: [])
    days = try Self.field(fields[2], range: 1...31, names: [])
    months = try Self.field(fields[3], range: 1...12, names: Self.monthNames, firstName: 1)
    weekdays = Set(try Self.field(fields[4], range: 0...7, names: Self.weekdayNames).map { $0 % 7 })
    daysRestricted = fields[2] != "*"
    weekdaysRestricted = fields[4] != "*"
  }

  /// Returns the expression of `minute` past `hour` on `weekdays` (0 for Sunday), every day when empty.
  public init(hour: Int, minute: Int, weekdays: Set<Int>) throws {
    guard (0...23).contains(hour), (0...59).contains(minute) else {
      throw ParseError(description: "no such time: \(hour):\(minute)")
    }
    minutes = [minute]
    hours = [hour]
    days = Set(1...31)
    months = Set(1...12)
    self.weekdays = weekdays.isEmpty ? Set(0...6) : weekdays
    daysRestricted = false
    weekdaysRestricted = !weekdays.isEmpty
  }

  /// Returns the index of a day name, `sun` being 0, nil for another word.
  public static func weekday(named name: String) -> Int? {
    return weekdayNames.firstIndex(of: String(name.lowercased().prefix(3)))
  }

  private static func field(_ text: String, range: ClosedRange<Int>, names: [String], firstName: Int = 0) throws -> Set<
    Int
  > {
    var values: Set<Int> = []
    for part in text.split(separator: ",") {
      let pieces = part.split(separator: "/", maxSplits: 1)
      let step = pieces.count == 2 ? Int(pieces[1]) : 1
      guard let step, step > 0 else {
        throw ParseError(description: "bad step in \(text)")
      }
      let span = String(pieces[0])
      var low = range.lowerBound
      var high = range.upperBound
      if span != "*" {
        let ends = span.split(separator: "-", maxSplits: 1).map(String.init)
        guard let first = value(ends[0], names: names, firstName: firstName) else {
          throw ParseError(description: "bad value \(ends[0]) in \(text)")
        }
        low = first
        high = pieces.count == 2 && ends.count == 1 ? range.upperBound : first
        if ends.count == 2 {
          guard let last = value(ends[1], names: names, firstName: firstName) else {
            throw ParseError(description: "bad value \(ends[1]) in \(text)")
          }
          high = last
        }
      }
      guard range.contains(low), range.contains(high), low <= high else {
        throw ParseError(description: "\(span) is outside \(range.lowerBound)-\(range.upperBound) in \(text)")
      }
      values.formUnion(stride(from: low, through: high, by: step))
    }
    return values
  }

  private static func value(_ text: String, names: [String], firstName: Int) -> Int? {
    if let number = Int(text) {
      return number
    }
    return names.firstIndex(of: text.lowercased()).map { $0 + firstName }
  }

  private func matchesDay(day: Int, weekday: Int) -> Bool {
    let dayMatches = days.contains(day)
    let weekdayMatches = weekdays.contains(weekday)
    if daysRestricted && weekdaysRestricted {
      return dayMatches || weekdayMatches
    }
    return dayMatches && weekdayMatches
  }

  /// Returns the first matching minute after `date` in `calendar`'s time zone, nil when none in the next 5 years.
  public func next(after date: Date, calendar: Calendar) -> Date? {
    guard let start = calendar.date(byAdding: .minute, value: 1, to: date),
      let startMinute = calendar.dateInterval(of: .minute, for: start)?.start
    else {
      return nil
    }
    let startDay = calendar.startOfDay(for: startMinute)
    let startHour = calendar.component(.hour, from: startMinute)
    let startOfMinute = calendar.component(.minute, from: startMinute)
    let sortedHours = hours.sorted()
    let sortedMinutes = minutes.sorted()
    for offset in 0..<(5 * 366) {
      guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else {
        return nil
      }
      let parts = calendar.dateComponents([.day, .month, .weekday], from: day)
      guard let month = parts.month, months.contains(month), let dayOfMonth = parts.day, let weekday = parts.weekday,
        matchesDay(day: dayOfMonth, weekday: weekday - 1)
      else {
        continue
      }
      for hour in sortedHours where offset > 0 || hour >= startHour {
        for minute in sortedMinutes where offset > 0 || hour > startHour || minute >= startOfMinute {
          if let candidate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
            candidate >= startMinute
          {
            return candidate
          }
        }
      }
    }
    return nil
  }
}
