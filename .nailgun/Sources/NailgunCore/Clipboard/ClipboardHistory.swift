import Foundation
import Yams

/// What a clipboard entry holds, a tab of the clipboard picker.
public enum ClipboardKind: CaseIterable, Sendable {
  /// A text copied with its HTML, e.g. from Google Docs, Sheets or a web page. A URL is a text made only of a web URL
  /// that is neither a pull request, a Jira issue nor a Confluence page, its tab listing those too (see
  /// `ClipboardEntry.isListed`). A Slack link is a text made only of the URL of a Slack channel or message (see
  /// `ClipboardEntry.slackLink`). An email is a text made only of email addresses, each kept once and forever. A secret
  /// is a text flagged as a possible secret, see `ClipboardEntry.secret`. A dictation is a transcript dictation pasted,
  /// see `ClipboardEntry.dictated`. Automatic lists the entries nailgun added itself, never a clip's own kind but a
  /// group of clips also listed in their kind's tab, see `ClipboardEntry.isAutomatic`.
  case text, richText, url, pullRequest, jira, confluence, slack, email, dictation, image, files, secret, automatic

  /// The symbol before the title of an entry nailgun added itself, see `ClipboardEntry.isAutomatic`.
  public static let automaticSymbol = "⚙︎"

  /// Name of the clipboard picker's first tab, listing every kind.
  public static let allTab = "All"
  /// Tabs of the clipboard picker: `allTab`, then each kind.
  public static let tabs = [allTab] + allCases.map(\.title)

  /// Name of its tab.
  public var title: String {
    switch self {
    case .text: return "Text"
    case .richText: return "Rich Text"
    case .url: return "URLs"
    case .pullRequest: return "GitHub"
    case .jira: return "Jira"
    case .confluence: return "Confluence"
    case .slack: return "Slack"
    case .email: return "Emails"
    case .dictation: return "Dictations"
    case .image: return "Images"
    case .files: return "Files"
    case .secret: return "Secrets"
    case .automatic: return "Automatic"
    }
  }

  /// Name of one clip of this kind, shown in its picker row.
  public var label: String {
    switch self {
    case .image: return "Image"
    case .url: return "URL"
    case .pullRequest: return "Pull Request"
    case .jira: return "Jira Issue"
    case .confluence: return "Confluence Page"
    case .slack: return "Slack Link"
    case .email: return "Email"
    case .dictation: return "Dictation"
    case .secret: return "Possible Secret"
    default: return title
    }
  }

  /// Whether its tab lists the copies of the same item once, see `ClipboardEntry.groupKey`.
  public var isGrouped: Bool {
    return self == .pullRequest || self == .jira || self == .confluence || self == .slack
  }

  /// Returns the positions of `entries` grouped by `ClipboardEntry.groupKey`, each group in the order of its entries,
  /// the groups in the order of their first entry, e.g. the latest copy first; an entry without a key is alone.
  public static func groups(_ entries: [ClipboardEntry]) -> [[Int]] {
    var groups: [[Int]] = []
    var positions: [String: Int] = [:]
    for (index, entry) in entries.enumerated() {
      guard let key = entry.groupKey else {
        groups.append([index])
        continue
      }
      if let position = positions[key] {
        groups[position].append(index)
      } else {
        positions[key] = groups.count
        groups.append([index])
      }
    }
    return groups
  }

  /// Returns the kind listed by the tab at `index` of `tabs`, nil for `allTab`.
  public static func ofTab(_ index: Int) -> ClipboardKind? {
    return index > 0 && index <= allCases.count ? allCases[index - 1] : nil
  }
}

/// A text, image or files copied to the clipboard. An image or files entry has a `text` describing it, to search.
public struct ClipboardEntry: Hashable, Sendable, Codable {
  /// Text shown for a redacted entry.
  public static let redactedText = "REDACTED"

  public var text: String
  public var date: Date
  /// Bundle ID of the app that was frontmost when the text was copied.
  public var app: String?
  /// Whether the copied text is a secret, e.g. from 1Password, so only the copy itself was recorded.
  public var redacted: Bool
  /// Path of the PNG file holding a copied image.
  public var image: String?
  /// Paths of copied files, e.g. in Finder.
  public var files: [String]?
  /// Path of the file holding the HTML copied with a text, e.g. Google Docs or Sheets rich text, to paste it as
  /// Markdown.
  public var html: String?
  /// The page the text was copied from, e.g. the active browser tab.
  public var source: ClipSource?
  /// The GitHub pull request the copied URL points to.
  public var pullRequest: ClipPullRequest?
  /// The pull request comment the copied URL links to.
  public var comment: ClipComment?
  /// The git commit the copied SHA names.
  public var commit: ClipCommit?
  /// The Jira issue the copied URL or issue key refers to.
  public var jiraIssue: ClipJiraIssue?
  /// The Confluence page the copied URL refers to.
  public var confluence: ClipConfluencePage?
  /// Whether it was copied by selecting it, see `AutoCopySelection`.
  public var selected = false
  /// The rules its text matched as a possible secret, e.g. `private-key`, by `ClipSecrets` when copied or by the
  /// periodic `gitleaks` scan, nil when not flagged.
  public var secret: [String]?
  /// Whether it is a transcript dictation pasted, not a copy.
  public var dictated = false
  /// Whether nailgun added it, not copied, e.g. a page visited, see `ClipboardHistory.recordBelowLatest`.
  public var automatic = false

  /// Whether nailgun added it rather than a copy: `automatic`, or a dictation pasted, recorded before that flag.
  public var isAutomatic: Bool {
    return automatic || dictated
  }

  public init(
    text: String, date: Date, app: String? = nil, redacted: Bool = false, image: String? = nil, files: [String]? = nil,
    html: String? = nil, source: ClipSource? = nil, pullRequest: ClipPullRequest? = nil, comment: ClipComment? = nil,
    commit: ClipCommit? = nil, jiraIssue: ClipJiraIssue? = nil, confluence: ClipConfluencePage? = nil,
    selected: Bool = false, dictated: Bool = false
  ) {
    self.text = text
    self.date = date
    self.app = app
    self.redacted = redacted
    self.image = image
    self.files = files
    self.html = html
    self.source = source
    self.pullRequest = pullRequest
    self.comment = comment
    self.commit = commit
    self.jiraIssue = jiraIssue
    self.confluence = confluence
    self.selected = selected
    self.dictated = dictated
  }

  /// The text searched in the pickers: the copied text, then the titles of its pull request and page.
  public var searchText: String {
    let parts = [
      text, pullRequest.map { $0.title + " " + $0.reference }, source?.title,
      comment.map { "@" + $0.author + " " + $0.body.prefix(200) }, commit.map { $0.subject + " " + $0.reference },
      jiraIssue.map { $0.title + " " + $0.reference }, confluence.map { ($0.title ?? "") + " " + ($0.space ?? "") },
    ]
    return parts.compactMap { $0 }.joined(separator: " ")
  }

  /// Whether it is plain text, neither an image nor files.
  public var isText: Bool { image == nil && files == nil }

  /// Whether it is a text made only of email addresses, e.g. a Google Groups address, never deleted by the history's
  /// size and age limits nor flagged by the secrets scan.
  public var isEmailAddress: Bool {
    guard isText && !redacted && text.contains("@") else {
      return false
    }
    let addresses = text.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" })
    return !addresses.isEmpty && addresses.allSatisfy { $0.wholeMatch(of: Self.emailPattern) != nil }
  }

  nonisolated(unsafe) private static let emailPattern =
    /[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}/

  /// What it holds, a redacted entry being text.
  public var kind: ClipboardKind {
    if image != nil {
      return .image
    }
    if files != nil {
      return .files
    }
    if secret != nil {
      return .secret
    }
    if dictated {
      return .dictation
    }
    if pullRequest != nil {
      return .pullRequest
    }
    if jiraIssue != nil {
      return .jira
    }
    if confluence != nil {
      return .confluence
    }
    if slackLink != nil {
      return .slack
    }
    if isEmailAddress {
      return .email
    }
    if isURL {
      return .url
    }
    return html == nil || redacted ? .text : .richText
  }

  /// Returns the alert of this copy: `Copied: ` and the first line of a text, cut at `limit` characters, with how many
  /// more lines it has, the description of an image or files, or a note for a secret.
  public func alertText(limit: Int = 80) -> String {
    if redacted {
      return "Copied a secret, not recorded"
    }
    guard isText else {
      return "Copied: " + text
    }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
      $0.trimmingCharacters(in: .whitespaces)
    }
    var first = lines.first { !$0.isEmpty } ?? ""
    if first.count > limit {
      first = String(first.prefix(limit)) + "…"
    }
    let more = lines.count - 1
    return "Copied: " + first + (more > 0 ? " (+\(more) more line\(more == 1 ? "" : "s"))" : "")
  }

  /// Whether `other` holds the same copy, whenever it was made.
  public func hasSameContent(as other: ClipboardEntry) -> Bool {
    return text == other.text && redacted == other.redacted && image == other.image && files == other.files
  }

  /// Whether the text is the URL of the page it was copied from, e.g. copied from a browser's address bar.
  public var isPageURL: Bool {
    return source.map { $0.url == text.trimmingCharacters(in: .whitespacesAndNewlines) } ?? false
  }

  /// Whether it is a text made only of a web URL, or a Jira issue, e.g. its bare key.
  public var isURL: Bool {
    guard isText, !redacted else {
      return false
    }
    return jiraIssue != nil
      || text.utf8.count <= Self.linkLimit
        && text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: Self.urlPattern) != nil
  }

  nonisolated(unsafe) private static let urlPattern = /https?:\/\/\S+/

  /// What its copies listed once by a grouped tab share (see `ClipboardKind.isGrouped`): its pull request, whichever
  /// of its pages, e.g. `/changes`, its Jira issue or its Confluence page; nil for another clip.
  public var groupKey: String? {
    if let pullRequest {
      return "github:" + pullRequest.reference
    }
    if let jiraIssue {
      return "jira:" + jiraIssue.key
    }
    if let confluence {
      return confluence.groupKey
    }
    return slackLink.map { "slack:" + SlackLinks.withoutQuery($0) }
  }

  /// Its text when only the URL of a Slack channel or message, e.g.
  /// `https://acme.slack.com/archives/C123/p1700000000000100`; nil otherwise.
  public var slackLink: String? {
    guard isText, !redacted else {
      return nil
    }
    guard text.utf8.count <= Self.linkLimit, text.contains(".slack.com/archives/") else {
      return nil
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.wholeMatch(of: Self.slackPattern) == nil ? nil : trimmed
  }

  /// Texts longer than this are never a lone link, sparing every picker keystroke a regex over long clips.
  static let linkLimit = 2048

  nonisolated(unsafe) private static let slackPattern = #/https://[A-Za-z0-9-]+\.slack\.com/archives/[A-Za-z0-9]+\S*/#

  /// Whether the clipboard picker's tab of `kind` lists it, every tab for nil: its own kind's, the URLs tab for a
  /// pull request, a Jira issue or another URL, and the Automatic tab for an entry nailgun added itself.
  public func isListed(in kind: ClipboardKind?) -> Bool {
    guard let kind else {
      return true
    }
    return self.kind == kind || (kind == .url && isURL) || (kind == .automatic && isAutomatic)
  }

  /// The URL of its pull request: the fetched one's, else its text's when only a pull request URL, before the fetch
  /// ends; nil for another clip.
  public var pullRequestURL: String? {
    if let pullRequest {
      return "https://github.com/\(pullRequest.repository)/pull/\(pullRequest.number)"
    }
    guard isText, !redacted, let url = GitHubPullRequestURL.parse(text) else {
      return nil
    }
    return "https://github.com/\(url.owner)/\(url.repository)/pull/\(url.number)"
  }

  /// The web page ⌘O opens in the browser: its Jira issue's, its text when only a web URL, e.g. a pull request's, else
  /// its commit's on GitHub, nil without one.
  public var webURL: String? {
    guard isText, !redacted else {
      return nil
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let isURL = trimmed.wholeMatch(of: Self.urlPattern) != nil
    return jiraIssue?.url ?? (isURL ? trimmed : nil) ?? commit?.url
  }

  /// Whether it can be pasted as CSV: a text with tabs, as tables copied from spreadsheets and web pages are.
  public var hasTable: Bool {
    return isText && !redacted && text.contains("\t")
  }

  /// Whether it is a text holding a Markdown table, e.g. to paste as CSV.
  public var hasMarkdownTable: Bool {
    return isText && !redacted && text.contains("|") && text.contains("-")
      && MarkdownTable.rows(markdown: text) != nil
  }

  /// Whether it can be quoted under a link to its page: a text with a page that is not only its URL.
  public var canQuote: Bool {
    return !redacted && (comment != nil || (source != nil && !isPageURL))
  }

  /// Whether it knows where it was copied from or what it refers to, its page or pull request.
  public var hasMetadata: Bool {
    source != nil || pullRequest != nil || comment != nil || commit != nil || jiraIssue != nil
  }

  /// Whether `other` holds the same copy with the same page and pull request, whenever it was made.
  public func hasSameMetadata(as other: ClipboardEntry) -> Bool {
    return hasSameContent(as: other) && source == other.source
      && pullRequest?.reference == other.pullRequest?.reference && commit?.reference == other.commit?.reference
      && jiraIssue?.key == other.jiraIssue?.key && confluence == other.confluence
  }

  /// Whether it is an older copy of `entry` that recording `entry` replaces: the same copy without a page or pull
  /// request, with the same ones, or email addresses, whatever their page.
  public func isOlderCopy(of entry: ClipboardEntry) -> Bool {
    return hasSameContent(as: entry) && (!hasMetadata || hasSameMetadata(as: entry) || isEmailAddress)
  }

  /// Returns the entry of copied `files`, described by their names.
  public static func files(_ paths: [String], date: Date, app: String?) -> ClipboardEntry {
    let names = paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
    return ClipboardEntry(text: names, date: date, app: app, files: paths)
  }

  /// Returns the entry of an image of `width` by `height` pixels saved at `path`.
  public static func image(at path: String, width: Int, height: Int, date: Date, app: String?) -> ClipboardEntry {
    return ClipboardEntry(text: "Image \(width)×\(height)", date: date, app: app, image: path)
  }

  /// Returns the entry of a secret copied at `date` while `app` was frontmost, without its text.
  public static func redacted(date: Date, app: String?) -> ClipboardEntry {
    return ClipboardEntry(text: redactedText, date: date, app: app, redacted: true)
  }

  private enum CodingKeys: String, CodingKey {
    case text, date, app, redacted, image, files, html, source, pullRequest, comment, commit, jiraIssue, confluence
    case selected, secret, dictated, automatic
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    text = try container.decode(String.self, forKey: .text)
    date = try container.decode(Date.self, forKey: .date)
    app = try container.decodeIfPresent(String.self, forKey: .app)
    redacted = try container.decodeIfPresent(Bool.self, forKey: .redacted) ?? false
    image = try container.decodeIfPresent(String.self, forKey: .image)
    files = try container.decodeIfPresent([String].self, forKey: .files)
    html = try container.decodeIfPresent(String.self, forKey: .html)
    source = try container.decodeIfPresent(ClipSource.self, forKey: .source)
    pullRequest = try container.decodeIfPresent(ClipPullRequest.self, forKey: .pullRequest)
    comment = try container.decodeIfPresent(ClipComment.self, forKey: .comment)
    commit = try container.decodeIfPresent(ClipCommit.self, forKey: .commit)
    jiraIssue = try container.decodeIfPresent(ClipJiraIssue.self, forKey: .jiraIssue)
    confluence = try container.decodeIfPresent(ClipConfluencePage.self, forKey: .confluence)
    selected = try container.decodeIfPresent(Bool.self, forKey: .selected) ?? false
    secret = try container.decodeIfPresent([String].self, forKey: .secret)
    dictated = try container.decodeIfPresent(Bool.self, forKey: .dictated) ?? false
    automatic = try container.decodeIfPresent(Bool.self, forKey: .automatic) ?? false
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(text, forKey: .text)
    try container.encode(date, forKey: .date)
    try container.encodeIfPresent(app, forKey: .app)
    if redacted {
      try container.encode(redacted, forKey: .redacted)
    }
    try container.encodeIfPresent(image, forKey: .image)
    try container.encodeIfPresent(files, forKey: .files)
    try container.encodeIfPresent(html, forKey: .html)
    try container.encodeIfPresent(source, forKey: .source)
    try container.encodeIfPresent(pullRequest, forKey: .pullRequest)
    try container.encodeIfPresent(comment, forKey: .comment)
    try container.encodeIfPresent(commit, forKey: .commit)
    try container.encodeIfPresent(jiraIssue, forKey: .jiraIssue)
    try container.encodeIfPresent(confluence, forKey: .confluence)
    if selected {
      try container.encode(selected, forKey: .selected)
    }
    if dictated {
      try container.encode(dictated, forKey: .dictated)
    }
    if automatic {
      try container.encode(automatic, forKey: .automatic)
    }
    try container.encodeIfPresent(secret, forKey: .secret)
  }
}

/// What to do with a copy.
public enum ClipboardDecision: Equatable, Sendable {
  /// Record its text.
  case record
  /// Record that a secret was copied, without its text.
  case redact
  /// Leave it out, e.g. transient content an app put on the clipboard.
  case skip
}

/// Copies whose text is never recorded: those made while one of `apps` was frontmost, or holding one of the pasteboard
/// `types`.
public struct ClipboardExceptions: Equatable, Sendable, Codable {
  /// Bundle IDs, e.g. `com.1password.1password`.
  public var apps: [String] = []
  /// Pasteboard types, e.g. `com.agilebits.onepassword`, set by 1Password even when it copies from another app.
  public var types: [String] = []

  public init(apps: [String] = [], types: [String] = []) {
    self.apps = apps
    self.types = types
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    apps = try container.decodeIfPresent([String].self, forKey: .apps) ?? []
    types = try container.decodeIfPresent([String].self, forKey: .types) ?? []
  }
}

/// The copies made to the clipboard, most recent first, without duplicates, none older than `maxAge`, apart from email
/// addresses, kept past `size` and `maxAge`.
public struct ClipboardHistory: Equatable, Sendable {
  /// Pasteboard type of secrets, whose text no clipboard manager records, see http://nspasteboard.org.
  public static let concealedType = "org.nspasteboard.ConcealedType"
  /// Pasteboard types of the content no clipboard manager records at all, see http://nspasteboard.org.
  public static let skippedTypes: Set<String> = [
    "org.nspasteboard.TransientType",
    "org.nspasteboard.AutoGeneratedType",
  ]

  public private(set) var entries: [ClipboardEntry]
  /// Number of entries kept at most.
  public var size: Int
  /// Seconds an entry is kept.
  public var maxAge: TimeInterval

  /// Returns the texts of up to `limit` text entries, the latest first, leaving out redacted ones, images and files.
  public func recentTexts(limit: Int) -> [String] {
    return Array(entries.lazy.filter { $0.isText && !$0.redacted }.map(\.text).prefix(limit))
  }

  public init(entries: [ClipboardEntry] = [], size: Int, maxAge: TimeInterval = .infinity) {
    self.size = size
    self.maxAge = maxAge
    self.entries = entries
    dropPastSize()
  }

  /// Returns what to do with content of `types` copied while `app` was frontmost.
  public static func decision(types: [String], app: String?, exceptions: ClipboardExceptions) -> ClipboardDecision {
    if types.contains(where: skippedTypes.contains) {
      return .skip
    }
    if types.contains(where: { $0 == concealedType || exceptions.types.contains($0) }) {
      return .redact
    }
    if let app, exceptions.apps.contains(app) {
      return .redact
    }
    return .record
  }

  /// Records `entry` first, removing an older entry with the same text, unless that one has a page or pull request
  /// `entry` does not have (`annotate` removes it once `entry` gets the same) and is not email addresses, kept once
  /// whatever their page, and drops the entries past `size` or older than `maxAge`. Returns whether the history
  /// changed, blank texts being ignored.
  @discardableResult
  public mutating func record(_ entry: ClipboardEntry) -> Bool {
    if size <= 0 || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return false
    }
    entries.removeAll { $0.isOlderCopy(of: entry) }
    entries.insert(entry, at: 0)
    dropPastSize()
    prune(now: entry.date)
    return true
  }

  /// Whether an entry, not redacted, holds `text`.
  public func contains(text: String) -> Bool {
    return entries.contains { $0.text == text && !$0.redacted }
  }

  /// Records `entry` second, below the latest entry, so the one ⌘V pastes stays first, e.g. a page visited rather than
  /// copied. Removes the older entries like `record`, and does nothing when the latest entry holds the same copy.
  /// Returns whether the history changed.
  @discardableResult
  public mutating func recordBelowLatest(_ entry: ClipboardEntry) -> Bool {
    var entry = entry
    entry.automatic = true
    if size <= 0 || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return false
    }
    if let latest = entries.first, latest.hasSameContent(as: entry) {
      return false
    }
    let latest = entries.first
    entries.removeAll { $0 != latest && $0.isOlderCopy(of: entry) }
    entries.insert(entry, at: min(1, entries.count))
    dropPastSize()
    prune(now: entry.date)
    return true
  }

  /// Removes the oldest entries past `size`, the email addresses being kept and not counted.
  private mutating func dropPastSize() {
    var kept = 0
    entries.removeAll { entry in
      if entry.isEmailAddress {
        return false
      }
      kept += 1
      return kept > max(0, size)
    }
  }

  /// Removes the entries older than `maxAge` at `now`, apart from email addresses, and returns whether any was removed.
  @discardableResult
  public mutating func prune(now: Date) -> Bool {
    let count = entries.count
    entries.removeAll { now.timeIntervalSince($0.date) > maxAge && !$0.isEmailAddress }
    return entries.count != count
  }

  /// Removes the entries copied from one of the `exceptions` apps, e.g. recorded before the app was added, keeping the
  /// redacted ones, and returns whether any was removed.
  @discardableResult
  public mutating func removeExceptions(_ exceptions: ClipboardExceptions) -> Bool {
    let count = entries.count
    entries.removeAll { entry in !entry.redacted && (entry.app.map(exceptions.apps.contains) ?? false) }
    return entries.count != count
  }

  /// Changes the latest entry with `text`, e.g. adding what was found about it after it was recorded, removes the
  /// older entries now holding the same copy with the same page and pull request, and returns whether there was one.
  @discardableResult
  public mutating func annotate(text: String, _ change: (inout ClipboardEntry) -> Void) -> Bool {
    guard let index = entries.firstIndex(where: { $0.text == text && !$0.redacted }) else {
      return false
    }
    change(&entries[index])
    let annotated = entries[index]
    entries = entries.enumerated().filter { $0.offset <= index || !$0.element.hasSameMetadata(as: annotated) }
      .map(\.element)
    return true
  }

  /// Removes `entry`, a redacted one included.
  public mutating func remove(_ entry: ClipboardEntry) {
    entries.removeAll { $0 == entry }
  }

  /// Removes the entries copied at or after `date`, e.g. the last 5 minutes, and returns how many were removed.
  @discardableResult
  public mutating func removeCopied(since date: Date) -> Int {
    let count = entries.count
    entries.removeAll { $0.date >= date }
    return count - entries.count
  }

  /// Merges `entry`, copied by a double ⌘C, into the previous copy: the most recent entry with another text, not
  /// redacted, becomes both texts on separate lines, first. The first ⌘C of the pair may already be recorded, so an
  /// entry with the same text is replaced. Returns the merged text, nil when there was nothing to merge into, the
  /// entry then being recorded as is.
  public mutating func merge(_ entry: ClipboardEntry) -> String? {
    entries.removeAll { $0.text == entry.text && !$0.redacted && $0.isText }
    guard entry.isText, let index = entries.firstIndex(where: { !$0.redacted && $0.isText }) else {
      record(entry)
      return nil
    }
    let merged = entries.remove(at: index).text + "\n" + entry.text
    record(ClipboardEntry(text: merged, date: entry.date, app: entry.app))
    return merged
  }

  /// Returns the image and HTML files in `paths` that no entry refers to, e.g. those of entries dropped since.
  public func unreferencedFiles(in paths: [String]) -> [String] {
    let referenced = Set(entries.compactMap(\.image) + entries.compactMap(\.html))
    return paths.filter { !referenced.contains($0) }
  }

  /// Removes the entry with `text`, leaving the redacted ones.
  public mutating func remove(text: String) {
    entries.removeAll { $0.text == text && !$0.redacted }
  }

  /// Returns the history saved in the SQLite database for `path`, see `ClipboardDatabase.path(for:)`, empty when
  /// missing or unreadable, first migrating the YAML file it replaces.
  public static func read(path: String, size: Int, maxAge: TimeInterval = .infinity) -> ClipboardHistory {
    return (try? load(path: path, size: size, maxAge: maxAge)) ?? ClipboardHistory(size: size, maxAge: maxAge)
  }

  /// Returns the history saved in the SQLite database for `path`, empty when missing, first migrating the YAML file it
  /// replaces. Throws when the database or the migration fails, e.g. a file that is not a database, so it is not
  /// overwritten with an empty history.
  public static func load(path: String, size: Int, maxAge: TimeInterval = .infinity) throws -> ClipboardHistory {
    let database = ClipboardDatabase.path(for: path)
    try ClipboardDatabase.migrate(legacyPath: ClipboardDatabase.legacyPath(for: database), to: database)
    let entries = try ClipboardDatabase.read(path: database)
    return ClipboardHistory(entries: entries ?? [], size: size, maxAge: maxAge)
  }

  /// Returns the entries of the YAML history file at `path`, used before the SQLite database, nil when missing or
  /// unreadable.
  static func readYAML(path: String) -> [ClipboardEntry]? {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
      return nil
    }
    return try? YAMLDecoder().decode([ClipboardEntry].self, from: content)
  }

  /// Saves the history to the SQLite database for `path`.
  public func write(path: String) throws {
    try ClipboardDatabase.write(entries, path: ClipboardDatabase.path(for: path))
  }
}
