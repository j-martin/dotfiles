import Foundation

/// The kinds of spaces, told apart by their folder name, or by the `subtype` of `type: ephemeral` (see `Space.kind`).
public enum SpaceKind: String, Sendable, Codable {
  /// `<date>-<name>`, e.g. `20261205-PLT-1234-fix-login-redirect`.
  case task
  /// `<date>-scratch-<title>`.
  case scratch
  /// `subtype: review` (`type: review` before), or, for the spaces made before, `<date>-review-<repo>-<number>-<title>`
  /// without a `type`.
  case review
  /// Undated, e.g. `dotfiles` or `catchall`.
  case undated
}

/// Space folder names: `<YYYYMMDD>-<name>`, or undated exceptions.
public enum SpaceName {
  /// The folder name of the catch-all space.
  public static let catchall = "catchall"

  /// Returns the folder name of a space made on `date`: `<YYYYMMDD>-<name>`.
  public static func folder(name: String, date: Date, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    let stamp = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    return stamp + "-" + name
  }

  /// Returns the `YYYYMMDD` date a folder name starts with, nil for an undated one.
  public static func date(of folder: String) -> String? {
    let prefix = folder.prefix(9)
    guard prefix.count == 9, prefix.last == "-", prefix.dropLast().allSatisfy(\.isASCII),
      prefix.dropLast().allSatisfy(\.isNumber)
    else {
      return nil
    }
    return String(prefix.dropLast())
  }

  /// Returns the folder name without its date, e.g. `PLT-1234-fix-login-redirect`.
  public static func undated(_ folder: String) -> String {
    return date(of: folder) == nil ? folder : String(folder.dropFirst(9))
  }

  /// Returns the kind of the space in `folder`.
  public static func kind(of folder: String) -> SpaceKind {
    guard date(of: folder) != nil else {
      return .undated
    }
    let name = undated(folder)
    if name.hasPrefix("scratch-") || name == "scratch" {
      return .scratch
    }
    if name.hasPrefix("review-") {
      return .review
    }
    return .task
  }

  /// Returns the first issue key in `text`, e.g. `PLT-1234`, nil without one.
  public static func ticket(in text: String) -> String? {
    guard let range = text.range(of: #"(?<![A-Za-z0-9])[A-Z][A-Z0-9]+-[0-9]+(?![0-9])"#, options: .regularExpression)
    else {
      return nil
    }
    return String(text[range])
  }

  /// Returns every issue key in `text`, each once, in order.
  public static func tickets(in text: String) -> [String] {
    var keys: [String] = []
    var rest = Substring(text)
    while let key = ticket(in: String(rest)), let range = rest.range(of: key) {
      if !keys.contains(key) {
        keys.append(key)
      }
      rest = rest[range.upperBound...]
    }
    return keys
  }

  /// Returns the name of a new space from what was typed and the ticket's title when known: an issue key at the start
  /// is kept as is, followed by the slug of the rest, else of `title`, e.g. `PLT-1234` and `Fix the login` →
  /// `PLT-1234-fix-the-login`; anything else is slugged, e.g. `My thing` → `my-thing`.
  public static func name(typed: String, title: String? = nil, maxLength: Int = 60) -> String {
    let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    if let key = ticket(in: trimmed), trimmed.hasPrefix(key) {
      let rest = String(trimmed.dropFirst(key.count))
      let words = Slug.make(rest).isEmpty ? (title ?? "") : rest
      let slug = Slug.make(words, maxLength: maxLength)
      return slug.isEmpty ? key : key + "-" + slug
    }
    return Slug.make(trimmed, maxLength: maxLength)
  }

  /// Returns what was typed for a new space with an issue URL replaced by its key, e.g.
  /// `https://acme.atlassian.net/browse/PLT-1234` → `PLT-1234`, so its title is fetched like a bare ticket's.
  public static func typed(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("http"), !trimmed.contains(where: \.isWhitespace),
      let match = trimmed.firstMatch(of: /(?:\/browse\/|[?&]selectedIssue=)([A-Z][A-Z0-9]+-[0-9]+)(?![0-9])/)
    else {
      return text
    }
    return String(match.1)
  }

  /// Returns the name of a new space for a pull request: the ticket of its title, else of its head branch, followed by
  /// the slug of its title without the ticket, e.g. `PLT-1234-fix-the-login`, else `<repo>-<number>-<title slug>`.
  public static func name(repo: String, number: Int, title: String, head: String?, maxLength: Int = 60) -> String {
    guard let key = ticket(in: title) ?? head.flatMap({ ticket(in: $0) }) else {
      return Slug.make("\(repo)-\(number)-\(title)", maxLength: maxLength)
    }
    return name(typed: key + " " + title.replacingOccurrences(of: key, with: " "), maxLength: maxLength)
  }
}
