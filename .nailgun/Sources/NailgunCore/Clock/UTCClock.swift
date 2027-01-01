import Foundation

/// The UTC time shown in the menu bar.
public enum UTCClock {
  /// Returns the title of `date`, e.g. `14:30 UTC`.
  public static func title(for date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d UTC", parts.hour ?? 0, parts.minute ?? 0)
  }

  /// Returns the seconds from `date` to the next minute.
  public static func secondsToNextMinute(from date: Date) -> TimeInterval {
    let seconds = date.timeIntervalSince1970
    return 60 - seconds.truncatingRemainder(dividingBy: 60)
  }
}
