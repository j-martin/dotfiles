import Foundation

/// Parses a simple natural language date at the end of a text.
///
///     "call bob in 30m"          -> in 30 minutes
///     "call bob tomorrow 9am"    -> tomorrow at 9:00
///     "call bob fri at 14:30"    -> next Friday at 14:30
///     "call bob tonight"         -> today at 20:00
///     "call bob 9pm"             -> today at 21:00 (tomorrow if already past)
///     "call bob at 7"            -> 19:00 (bare 1-11 means pm; "at 07" or "7am" for morning)
public enum NlpDate {
  /// Hour of a date without a time.
  public static let defaultHour = 9
  /// Hour of "tonight".
  public static let tonightHour = 20

  private static let units: [String: Double] = [
    "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60,
    "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600,
    "d": 86400, "day": 86400, "days": 86400,
    "w": 604800, "wk": 604800, "week": 604800, "weeks": 604800,
  ]

  private static let weekdays: [String: Int] = [
    "sun": 1, "sunday": 1, "mon": 2, "monday": 2, "tue": 3, "tues": 3, "tuesday": 3, "wed": 4, "wednesday": 4,
    "thu": 5, "thur": 5, "thurs": 5, "thursday": 5, "fri": 6, "friday": 6, "sat": 7, "saturday": 7,
  ]

  private static let months: [String: Int] = [
    "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10,
    "nov": 11, "dec": 12,
  ]

  /// Returns `text` without its trailing date, and that date, nil when there is none.
  public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> (
    title: String, due: Date?
  ) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)

    if let groups = SlackText.capture(#"^(.*?)\s+in\s+([0-9]+)\s*([A-Za-z]+)$"#, in: text),
      let amount = Double(groups[1]), let unit = units[groups[2].lowercased()]
    {
      return (groups[0], now.addingTimeInterval(amount * unit))
    }

    var title = text
    var days: Int?
    var dayHour: Int?
    var time: (hour: Int, minute: Int)?
    for _ in 0..<2 {
      if time == nil, let taken = takeTime(title) {
        title = taken.rest
        time = (taken.hour, taken.minute)
      }
      if days == nil, let taken = takeDay(title, weekday: calendar.component(.weekday, from: now)) {
        title = taken.rest
        days = taken.days
        dayHour = taken.hour
      }
    }
    if days == nil && time == nil {
      return (text, nil)
    }

    let today = calendar.startOfDay(for: now)
    func date(daysFromToday: Int, hour: Int, minute: Int) -> Date? {
      guard let day = calendar.date(byAdding: .day, value: daysFromToday, to: today) else {
        return nil
      }
      return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }
    guard
      var due = date(
        daysFromToday: days ?? 0, hour: time?.hour ?? dayHour ?? defaultHour, minute: time?.minute ?? 0)
    else {
      return (text, nil)
    }
    if days == nil, due <= now, let time, let tomorrow = date(daysFromToday: 1, hour: time.hour, minute: time.minute) {
      due = tomorrow
    }
    return (title, due)
  }

  /// Returns the date as Slack shows it, e.g. "Yesterday at 10:54" or "Oct 30th at 9:00 AM", nil when unknown.
  public static func parseSlack(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Date? {
    guard let groups = SlackText.capture(#"^(.*?)\s+at\s+([0-9]{1,2}):([0-9]{2})\s*([ap]?m?)$"#, in: text.lowercased()),
      var hour = Int(groups[1]), let minute = Int(groups[2])
    else {
      return nil
    }
    let day = groups[0]
    let meridiem = groups[3]
    if meridiem == "pm" && hour < 12 {
      hour += 12
    } else if meridiem == "am" && hour == 12 {
      hour = 0
    }
    let today = calendar.startOfDay(for: now)
    let offsets = ["today": 0, "tomorrow": 1, "yesterday": -1]
    var base: Date?
    if let offset = offsets[day] {
      base = calendar.date(byAdding: .day, value: offset, to: today)
    } else if let weekday = weekdays[day] {
      let offset = (weekday - calendar.component(.weekday, from: now) + 7) % 7
      base = calendar.date(byAdding: .day, value: offset, to: today)
    } else if let monthDay = SlackText.capture(#"^([a-z]{3})[a-z]*\.?\s+([0-9]{1,2})[a-z]*$"#, in: day),
      let month = months[monthDay[0]], let dayOfMonth = Int(monthDay[1])
    {
      var components = calendar.dateComponents([.year], from: now)
      components.month = month
      components.day = dayOfMonth
      base = calendar.date(from: components)
    }
    guard let base else {
      return nil
    }
    return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)
  }

  private static func takeDay(_ text: String, weekday: Int) -> (rest: String, days: Int, hour: Int?)? {
    guard
      let groups = SlackText.capture(#"^(.*?)\s+on\s+([A-Za-z2][A-Za-z]*)$"#, in: text)
        ?? SlackText.capture(#"^(.*?)\s+([A-Za-z2][A-Za-z]*)$"#, in: text)
    else {
      return nil
    }
    let rest = groups[0]
    let word = groups[1].lowercased()
    switch word {
    case "today":
      return (rest, 0, nil)
    case "tonight":
      return (rest, 0, tonightHour)
    case _ where isTomorrow(word):
      return (rest, 1, nil)
    default:
      guard let target = weekdays[word] else {
        return nil
      }
      let offset = (target - weekday + 7) % 7
      return (rest, offset == 0 ? 7 : offset, nil)
    }
  }

  /// The shorthands of "tomorrow" too short to be caught as its typos.
  private static let tomorrowShorthands: Set<String> = [
    "tmr", "tmrw", "tmw", "tmro", "tmrow", "tmrrw", "tom", "tomo", "tomm", "tmorrow", "2mrw", "2moro", "2morrow",
    "2morow",
  ]

  /// Whether `word`, lowercased, means tomorrow: "tomorrow", a shorthand, or a typo of it, any word of 5 letters or more
  /// starting with "t" at most 2 edits (a transposition counting as one) away, e.g. "tommorow", "tomorow", "tomrorow".
  static func isTomorrow(_ word: String) -> Bool {
    if word == "tomorrow" || tomorrowShorthands.contains(word) {
      return true
    }
    return word.count >= 5 && word.hasPrefix("t") && editDistance(word, "tomorrow") <= 2
  }

  /// The optimal string alignment distance between `a` and `b`: insertions, deletions, substitutions and
  /// transpositions of adjacent letters.
  private static func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a)
    let b = Array(b)
    var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in 0...a.count {
      d[i][0] = i
    }
    for j in 0...b.count {
      d[0][j] = j
    }
    for i in stride(from: 1, through: a.count, by: 1) {
      for j in stride(from: 1, through: b.count, by: 1) {
        let cost = a[i - 1] == b[j - 1] ? 0 : 1
        d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
        if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
          d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
        }
      }
    }
    return d[a.count][b.count]
  }

  private static func takeTime(_ text: String) -> (rest: String, hour: Int, minute: Int)? {
    let patterns = [
      #"^(.*?)\s+at\s+([0-9]{1,2}):?([0-9]{0,2})\s*([aApP]?[mM]?)$"#,
      #"^(.*?)\s+([0-9]{1,2}):([0-9]{2})\s*([aApP]?[mM]?)$"#,
      #"^(.*?)\s+([0-9]{1,2})(:?)\s*([aApP][mM])$"#,
    ]
    for pattern in patterns {
      guard let groups = SlackText.capture(pattern, in: text), var hour = Int(groups[1]) else {
        continue
      }
      let minute = Int(groups[2]) ?? 0
      let meridiem = groups[3].lowercased()
      let hasLeadingZero = groups[1].hasPrefix("0")
      if meridiem == "" && !hasLeadingZero && hour >= 1 && hour < 12 {
        hour += 12
      } else if meridiem == "pm" && hour < 12 {
        hour += 12
      } else if meridiem == "am" && hour == 12 {
        hour = 0
      }
      if hour < 24 && minute < 60 {
        return (groups[0], hour, minute)
      }
    }
    return nil
  }
}
