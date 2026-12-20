import Foundation

/// How long ago a moment was, in a short form for pickers and listings.
public enum RelativeTime {
  /// Returns how long ago `date` was: "just now", "5 min ago", "3 h ago", "2 d ago".
  public static func ago(_ date: Date, now: Date = Date()) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(date)))
    switch seconds {
    case ..<60: return "just now"
    case ..<3600: return "\(seconds / 60) min ago"
    case ..<86400: return "\(seconds / 3600) h ago"
    default: return "\(seconds / 86400) d ago"
    }
  }
}
