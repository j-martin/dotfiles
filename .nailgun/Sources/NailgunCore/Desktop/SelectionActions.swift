import Foundation

/// What to do with the selected text.
public enum SelectionAction: Equatable, Sendable {
  case openURL(String)
  case epoch(Double)
  case search(String)
}

/// The decisions of the selection actions.
public enum SelectionActions {
  /// The search engine URL, followed by the encoded text.
  public static let defaultSearchURL = "https://www.google.ca/search?q="

  /// Returns what to do with `text`: open it when it has a URL, show how long ago it is when it is a Unix epoch of
  /// at least ten digits starting with 1, else search it.
  public static func classify(_ text: String) -> SelectionAction {
    if text.contains("http://") || text.contains("https://") {
      return .openURL(text)
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let regex = try? NSRegularExpression(pattern: #"1\d{9,}"#),
      regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil, let number = Double(trimmed)
    {
      return .epoch(number)
    }
    return .search(text)
  }

  /// Returns the URL searching `text` with the engine `searchURL`.
  public static func searchURL(_ searchURL: String, text: String) -> String {
    return searchURL + EmacsCapture.encodeForQuery(text)
  }

  /// Returns how long before `now`, in seconds, the epoch `value` is, in minutes, hours, days and months, `value`
  /// being in milliseconds when past 10^12.
  public static func ageDescription(epoch value: Double, now: Double) -> String {
    let seconds = value > 1_000_000_000_000 ? value / 1000 : value
    let diff = now - seconds
    func round(_ number: Double) -> String {
      return String(Int(number.rounded(.down)))
    }
    return round(diff / 60) + " mins / " + round(diff / 60 / 60) + " hours / " + round(diff / 60 / 60 / 24)
      + " days / " + round(diff / 60 / 60 / 24 / 30) + " months ago"
  }

  /// Returns the non-empty lines of `text`, the ones typed by `selection.paste`.
  public static func lines(of text: String) -> [String] {
    return text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }).map(String.init)
  }
}
