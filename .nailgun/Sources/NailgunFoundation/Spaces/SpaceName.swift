import Foundation

/// The kinds of spaces, told apart by their directory name, or by the `subtype` of `type: ephemeral` (see `Space.kind`).
public enum SpaceKind: String, Sendable, Codable {
  /// `<date>-<name>`, e.g. `20261205-PLT-1234-fix-login-redirect`.
  case task
  /// `<date>-scratch-<title>`.
  case scratch
  /// `subtype: review` (`type: review` before), or, for the spaces made before, `<date>-review-<repository>-<number>-<title>`
  /// without a `type`.
  case review
  /// Undated, e.g. `dotfiles` or `catchall`.
  case undated
}

/// Space directory names: `<YYYYMMDD>-<name>`, or undated exceptions.
public enum SpaceName {
  /// The directory name of the catch-all space.
  public static let catchall = "catchall"
  /// The directory name of the dotfiles space.
  public static let dotfiles = "dotfiles"

  /// Returns the directory name of a space made on `date`: `<YYYYMMDD>-<name>`.
  public static func directory(name: String, date: Date, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    let stamp = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    return stamp + "-" + name
  }

  /// Returns the `YYYYMMDD` date a directory name starts with, nil for an undated one.
  public static func date(of directory: String) -> String? {
    let prefix = directory.prefix(9)
    guard prefix.count == 9, prefix.last == "-", prefix.dropLast().allSatisfy(\.isASCII),
      prefix.dropLast().allSatisfy(\.isNumber)
    else {
      return nil
    }
    return String(prefix.dropLast())
  }

  /// Returns the directory name without its date, e.g. `PLT-1234-fix-login-redirect`.
  public static func undated(_ directory: String) -> String {
    return date(of: directory) == nil ? directory : String(directory.dropFirst(9))
  }

  /// Returns the kind of the space in `directory`.
  public static func kind(of directory: String) -> SpaceKind {
    guard date(of: directory) != nil else {
      return .undated
    }
    let name = undated(directory)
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

  /// The words a short name leaves out: the type of a conventional commit or branch at its start, and fillers.
  static let branchTypes: Set<String> = [
    "feat", "feature", "fix", "bugfix", "hotfix", "chore", "refactor", "docs", "test", "ci", "perf", "build", "style",
    "revert",
  ]
  static let fillers: Set<String> = [
    "a", "an", "the", "to", "of", "in", "on", "for", "and", "or", "with", "from", "into", "at", "by", "is", "be", "its",
    "it", "that", "this", "when", "due", "nojira", "no-jira", "no-jira-ticket", "no-ticket",
  ]

  /// Returns the words naming something in short, slugged: the first `count` of `text`, without the issue keys, a
  /// branch or commit type at the start (`fix(PLT-1): …`, `feat/…`), filler words or a no-ticket placeholder, e.g.
  /// `Fix the login redirect when the session expires` → `fix-login-redirect-session`.
  public static func shortWords(_ text: String, count: Int = 4) -> [String] {
    var cleaned = text
    for key in tickets(in: text) {
      cleaned = cleaned.replacingOccurrences(of: key, with: " ")
    }
    var slug = Slug.make(cleaned)
    for placeholder in ["no-jira-ticket", "no-jira", "no-ticket"] {
      slug = ("-" + slug + "-").replacingOccurrences(of: "-" + placeholder + "-", with: "-")
      slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
    var words = slug.split(separator: "-").map(String.init)
    let typed = text.trimmingCharacters(in: .whitespaces).lowercased()
    if let first = words.first, branchTypes.contains(first), words.count > 1,
      typed.hasPrefix(first + "/") || typed.hasPrefix(first + "(") || typed.hasPrefix(first + ":")
    {
      words.removeFirst()
    }
    return Array(words.filter { !fillers.contains($0) }.prefix(count))
  }

  /// Returns the name of a new space from what was typed and the ticket's title when known: an issue key at the start
  /// is kept as is, followed by the slug of the words typed after it, else of a few words of `title`
  /// (`shortWords`), e.g. `PLT-1234` and `Fix the login redirect when the session expires` →
  /// `PLT-1234-fix-login-redirect-session`; anything else is slugged, e.g. `My thing` → `my-thing`.
  public static func name(typed: String, title: String? = nil, maxLength: Int = 60) -> String {
    let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    if let key = ticket(in: trimmed), trimmed.hasPrefix(key) {
      let rest = String(trimmed.dropFirst(key.count))
      let slug =
        Slug.make(rest).isEmpty
        ? shortWords(title ?? "").joined(separator: "-") : Slug.make(rest, maxLength: maxLength)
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
  /// a few words of its title (`shortWords`), e.g. `PLT-1234-fix-login`, else `<repository>-<number>-<words>`.
  public static func name(repository: String, number: Int, title: String, head: String?, maxLength: Int = 60) -> String
  {
    let words = shortWords(title)
    guard let key = ticket(in: title) ?? head.flatMap({ ticket(in: $0) }) else {
      return Slug.make(([repository, String(number)] + words).joined(separator: "-"), maxLength: maxLength)
    }
    return ([key] + words).joined(separator: "-")
  }
}
