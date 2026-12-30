import Foundation

/// The page a text was copied from, e.g. the active browser tab.
public struct ClipSource: Hashable, Sendable, Codable {
  public var title: String
  public var url: String

  public init(title: String, url: String) {
    self.title = title
    self.url = url
  }
}

/// The GitHub pull request a copied URL points to.
public struct ClipPullRequest: Hashable, Sendable, Codable {
  /// `owner/name` of its repository.
  public var repository: String
  public var number: Int
  public var title: String
  /// Login of its author.
  public var author: String
  /// `Open`, `Draft`, `Merged` or `Closed`.
  public var state: String
  /// Its description, cut to `maxBody` characters, its line endings `\n`.
  public var body: String?
  public var headBranch: String?
  public var baseBranch: String?
  public var additions: Int?
  public var deletions: Int?
  public var changedFiles: Int?
  /// ISO 8601 date of its last update.
  public var updatedAt: String?

  /// Characters of the description kept, enough for a preview.
  public static let maxBody = 4000

  public init(
    repository: String, number: Int, title: String, author: String, state: String, body: String? = nil,
    headBranch: String? = nil, baseBranch: String? = nil, additions: Int? = nil, deletions: Int? = nil,
    changedFiles: Int? = nil, updatedAt: String? = nil
  ) {
    self.repository = repository
    self.number = number
    self.title = title
    self.author = author
    self.state = state
    self.body = body
    self.headBranch = headBranch
    self.baseBranch = baseBranch
    self.additions = additions
    self.deletions = deletions
    self.changedFiles = changedFiles
    self.updatedAt = updatedAt
  }

  /// Reads the pull request of the answer of GitHub's REST API `repos/<owner>/<name>/pulls/<number>`.
  public init(apiJSON data: Data) throws {
    struct Answer: Decodable {
      struct User: Decodable {
        var login: String
      }
      struct Base: Decodable {
        struct Repository: Decodable {
          var fullName: String
        }
        var ref: String?
        var repo: Repository
      }
      struct Head: Decodable {
        var ref: String?
      }
      var number: Int
      var title: String
      var state: String
      var draft: Bool?
      var mergedAt: String?
      var user: User
      var base: Base
      var head: Head?
      var body: String?
      var additions: Int?
      var deletions: Int?
      var changedFiles: Int?
      var updatedAt: String?
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let answer = try decoder.decode(Answer.self, from: data)
    let body = answer.body.map { body in
      let text = body.replacingOccurrences(of: "\r\n", with: "\n").replacing(#/<!--[\s\S]*?-->/#, with: "")
      return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxBody))
    }
    self.init(
      repository: answer.base.repo.fullName, number: answer.number, title: answer.title, author: answer.user.login,
      state: Self.state(apiState: answer.state, draft: answer.draft ?? false, merged: answer.mergedAt != nil),
      body: body, headBranch: answer.head?.ref, baseBranch: answer.base.ref, additions: answer.additions,
      deletions: answer.deletions, changedFiles: answer.changedFiles, updatedAt: answer.updatedAt)
  }

  /// Returns the preview of the pull request: its title, reference, state and author, branches and changes, when it
  /// was `updated`, e.g. `2 hr. ago`, then its description.
  public func preview(updated: String?) -> String {
    var lines = [title, "\(reference) · \(state) · @\(author)"]
    var branches = [String]()
    if let headBranch, let baseBranch {
      branches.append("\(headBranch) → \(baseBranch)")
    }
    if let additions, let deletions, let changedFiles {
      branches.append("+\(additions) −\(deletions) in \(changedFiles) file\(changedFiles == 1 ? "" : "s")")
    }
    if !branches.isEmpty {
      lines.append(branches.joined(separator: " · "))
    }
    if let updated {
      lines.append("Updated \(updated)")
    }
    var preview = lines.joined(separator: "\n")
    if let body = body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
      preview += "\n\n" + body
    }
    return preview
  }

  /// Returns the state shown for a pull request of the API `state`, `open` or `closed`.
  public static func state(apiState: String, draft: Bool, merged: Bool) -> String {
    if merged {
      return "Merged"
    }
    if apiState == "closed" {
      return "Closed"
    }
    return draft ? "Draft" : "Open"
  }

  /// `owner/name#number`.
  public var reference: String { "\(repository)#\(number)" }
}

/// A GitHub pull request URL, e.g. `https://github.com/owner/name/pull/42/files`.
/// A comment of a pull request linked from its URL fragment.
public enum GitHubCommentReference: Hashable, Sendable {
  /// `#issuecomment-<id>`, in the conversation.
  case issueComment(Int)
  /// `#discussion_r<id>`, or `#r<id>` in the Files view, on a line of the diff.
  case reviewComment(Int)
  /// `#pullrequestreview-<id>`.
  case review(Int)
}

/// A GitHub pull request URL, e.g. `https://github.com/owner/name/pull/42/files`, and the comment it links to.
public struct GitHubPullRequestURL: Equatable, Sendable {
  public var owner: String
  public var repository: String
  public var number: Int
  public var comment: GitHubCommentReference? = nil

  /// Returns the pull request of `text` when it is only a pull request URL, surrounding whitespace aside.
  public static func parse(_ text: String) -> GitHubPullRequestURL? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      let match = trimmed.wholeMatch(
        of: #/https?://(?:www\.)?github\.com/([\w.-]+)/([\w.-]+)/pull/(\d+)(?:[/?#]\S*)?/#),
      let number = Int(match.3)
    else {
      return nil
    }
    let fragment = trimmed.split(separator: "#", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
    return GitHubPullRequestURL(
      owner: String(match.1), repository: String(match.2), number: number, comment: commentReference(fragment))
  }

  /// Returns the comment a URL `fragment` links to, nil for another fragment.
  private static func commentReference(_ fragment: String) -> GitHubCommentReference? {
    if let match = fragment.wholeMatch(of: #/issuecomment-(\d+)/#), let id = Int(match.1) {
      return .issueComment(id)
    }
    if let match = fragment.wholeMatch(of: #/(?:discussion_)?r(\d+)/#), let id = Int(match.1) {
      return .reviewComment(id)
    }
    if let match = fragment.wholeMatch(of: #/pullrequestreview-(\d+)/#), let id = Int(match.1) {
      return .review(id)
    }
    return nil
  }

  /// Path of the pull request in GitHub's REST API.
  public var apiPath: String { "repos/\(owner)/\(repository)/pulls/\(number)" }

  /// Path of the linked comment in GitHub's REST API, nil without one.
  public var commentAPIPath: String? {
    switch comment {
    case .issueComment(let id): return "repos/\(owner)/\(repository)/issues/comments/\(id)"
    case .reviewComment(let id): return "repos/\(owner)/\(repository)/pulls/comments/\(id)"
    case .review(let id): return "repos/\(owner)/\(repository)/pulls/\(number)/reviews/\(id)"
    case nil: return nil
    }
  }
}

/// A comment of a GitHub pull request a copied URL links to.
public struct ClipComment: Hashable, Sendable, Codable {
  /// `Comment`, `Review comment` or `Review`.
  public var kind: String
  /// Login of its author.
  public var author: String
  /// Its Markdown, line endings `\n`.
  public var body: String
  /// File and line of a review comment.
  public var path: String?
  public var line: Int?
  /// State of a review, e.g. `Approved`.
  public var state: String?

  public init(
    kind: String, author: String, body: String, path: String? = nil, line: Int? = nil, state: String? = nil
  ) {
    self.kind = kind
    self.author = author
    self.body = body
    self.path = path
    self.line = line
    self.state = state
  }

  /// Reads the comment of `reference` from the answer of GitHub's REST API.
  public init(apiJSON data: Data, reference: GitHubCommentReference) throws {
    struct Answer: Decodable {
      struct User: Decodable {
        var login: String
      }
      var user: User
      var body: String?
      var path: String?
      var line: Int?
      var originalLine: Int?
      var state: String?
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let answer = try decoder.decode(Answer.self, from: data)
    let body = String(
      (answer.body ?? "").replacingOccurrences(of: "\r\n", with: "\n").prefix(ClipPullRequest.maxBody))
    switch reference {
    case .issueComment:
      self.init(kind: "Comment", author: answer.user.login, body: body)
    case .reviewComment:
      self.init(
        kind: "Review comment", author: answer.user.login, body: body, path: answer.path,
        line: answer.line ?? answer.originalLine)
    case .review:
      self.init(
        kind: "Review", author: answer.user.login, body: body,
        state: answer.state.map { $0.replacingOccurrences(of: "_", with: " ").capitalized })
    }
  }

  /// Returns `<kind> by @<author> on <title> (<owner/name#42>)`, the review state after the kind.
  public func title(pullRequest: ClipPullRequest?) -> String {
    let kind = state.map { "\(self.kind) (\($0))" } ?? self.kind
    let on = pullRequest.map { " on \($0.title) (\($0.reference))" } ?? ""
    return "\(kind) by @\(author)" + on
  }

  /// Returns the preview of the comment: its title, its file and line, then its Markdown.
  public func preview(pullRequest: ClipPullRequest?) -> String {
    var lines = [title(pullRequest: pullRequest)]
    if let path {
      lines.append(line.map { "\(path):\($0)" } ?? path)
    }
    return lines.joined(separator: "\n") + (body.isEmpty ? "" : "\n\n" + body)
  }
}

/// Markdown made of clips and what is known about them.
public enum ClipMarkdown {
  /// Returns the Markdown link of a clip from what is known about it, its commit, comment, pull request, Jira issue or
  /// page, nil without any.
  public static func link(_ entry: ClipboardEntry) -> String? {
    if let commit = entry.commit, let link = commitLink(commit) {
      return link
    }
    if let comment = entry.comment {
      return commentLink(comment, pullRequest: entry.pullRequest, url: entry.text)
    }
    if let pullRequest = entry.pullRequest {
      return pullRequestLink(pullRequest, url: entry.text)
    }
    if let issue = entry.jiraIssue {
      return jiraLink(issue)
    }
    if let page = entry.confluence, let title = page.title ?? (entry.isPageURL ? entry.source?.title : nil) {
      return Markdown.link(title: title, url: page.url)
    }
    if entry.isPageURL, let source = entry.source {
      return pageLink(source)
    }
    return nil
  }

  /// Returns the link of `text` (see `link(_:)`) from the first of `entries` holding it, surrounding whitespace aside,
  /// that knows what it is: a newer copy may not know the title an older one does, e.g. a page visited before.
  public static func link(forText text: String, in entries: [ClipboardEntry]) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return nil
    }
    return
      entries.lazy.filter {
        !$0.redacted && $0.isText && $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
      }
      .compactMap(link).first
  }

  /// Returns what `{clipboard:link}` (`ml␣␣`) writes for `text`: its link (see `link(forText:in:)`), else, for text
  /// copied from a page, a link to that page titled after it then the text quoted below it, nil when neither is known.
  public static func linkOrQuote(forText text: String, in entries: [ClipboardEntry]) -> String? {
    if let link = link(forText: text, in: entries) {
      return link
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let source = entries.first(where: {
        !$0.redacted && $0.isText && !$0.isPageURL && $0.source != nil
          && $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
      })?.source
    else {
      return nil
    }
    return quote(trimmed, source: source)
  }

  /// Returns a link to a pull request titled after it and its reference: `[Title (owner/name#42)](url)`.
  public static func pullRequestLink(_ pullRequest: ClipPullRequest, url: String) -> String {
    return Markdown.link(
      title: "\(pullRequest.title) (\(pullRequest.reference))", url: url.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  /// Returns a link to a Jira issue titled after it and its key: `[Summary (ABC-1)](url)`, `[ABC-1](url)` until it is
  /// looked up.
  public static func jiraLink(_ issue: ClipJiraIssue) -> String {
    let title = issue.title == issue.key ? issue.key : "\(issue.title) (\(issue.key))"
    return Markdown.link(title: title, url: issue.url)
  }

  /// Returns a link to the comment at `url` titled after it.
  public static func commentLink(_ comment: ClipComment, pullRequest: ClipPullRequest?, url: String) -> String {
    return Markdown.link(
      title: comment.title(pullRequest: pullRequest), url: url.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// Returns a link to the comment at `url` then its Markdown quoted below it.
  public static func commentQuote(_ comment: ClipComment, pullRequest: ClipPullRequest?, url: String) -> String {
    let link = commentLink(comment, pullRequest: pullRequest, url: url)
    return comment.body.isEmpty ? link : link + "\n\n" + Markdown.quote(comment.body)
  }

  /// Returns a link to `source` titled after it.
  public static func pageLink(_ source: ClipSource) -> String {
    return Markdown.link(title: source.title, url: source.url)
  }

  /// Returns a link to `source` then `text` quoted below it.
  public static func quote(_ text: String, source: ClipSource) -> String {
    return Markdown.link(title: source.title, url: source.url) + "\n\n" + Markdown.quote(text)
  }

  /// Returns `text` as a code block under a link to the page it was copied from: `[Title](url)`, a blank line, then
  /// the fenced code.
  public static func codeQuote(_ text: String, source: ClipSource) -> String {
    return Markdown.link(title: source.title, url: source.url) + "\n\n" + Markdown.codeBlock(text)
  }
}

/// The pull requests looked up lately, by API path, so a copied URL or an opened picker does not ask GitHub again
/// before `lifetime` seconds.
public struct PullRequestCache: Sendable {
  public var lifetime: TimeInterval
  private var entries: [String: (pullRequest: ClipPullRequest, date: Date)] = [:]

  public init(lifetime: TimeInterval) {
    self.lifetime = lifetime
  }

  /// Returns the pull request of `key` looked up less than `lifetime` seconds before `now`.
  public func fresh(_ key: String, now: Date) -> ClipPullRequest? {
    guard let entry = entries[key], now.timeIntervalSince(entry.date) <= lifetime else {
      return nil
    }
    return entry.pullRequest
  }

  /// Records `pullRequest` as looked up at `now`.
  public mutating func store(_ pullRequest: ClipPullRequest, key: String, now: Date) {
    entries[key] = (pullRequest, now)
  }

  /// Returns the `keys` without a fresh pull request, in order, once each.
  public func stale(_ keys: [String], now: Date) -> [String] {
    var seen: Set<String> = []
    return keys.filter { fresh($0, now: now) == nil && seen.insert($0).inserted }
  }
}

/// The details of a clip shown beside its preview: where it was copied from and what it refers to.
public enum ClipDetails {
  /// Returns the page, pull request, `app` and when it was `copied` of a clip with a page or pull request, one per
  /// line, nil without either.
  public static func text(_ entry: ClipboardEntry, app: String?, copied: String) -> String? {
    guard entry.hasMetadata else {
      return nil
    }
    var lines: [String] = []
    if let source = entry.source {
      lines += ["Page    " + source.title, "URL     " + source.url]
    }
    if let pullRequest = entry.pullRequest {
      lines.append("PR      \(pullRequest.reference) · \(pullRequest.state) · @\(pullRequest.author)")
    }
    if let commit = entry.commit {
      lines.append("Commit  \(commit.reference) · \(commit.subject) · \(commit.author)")
    }
    if let issue = entry.jiraIssue {
      lines.append("Jira    " + issue.reference)
    }
    if let app {
      lines.append("App     " + app)
    }
    lines.append("Copied  " + copied)
    return lines.joined(separator: "\n")
  }
}

/// A way to paste a clip, e.g. as Markdown, titled after its picker shortcut.
public struct ClipOption: Equatable, Sendable {
  public var title: String
  public var text: String

  public init(title: String, text: String) {
    self.title = title
    self.text = text
  }
}

/// The ways to paste a clip, shown under its preview: the rows of the clipboard picker's ⌘M picker
/// (`ClipPasteAction`) knowing something about it, not the plain Markdown ones every text gets, each with the text it
/// pastes.
public enum ClipOptions {
  /// Returns the options of the text clip `entry`, `html` being the content of its HTML file, those without a text
  /// left out. Parses HTML: not on the main thread for large ones.
  public static func options(for entry: ClipboardEntry, html: String?) -> [ClipOption] {
    let markdown = html.flatMap(HTMLMarkdown.markdown(html:))
    return ClipPasteAction.applying(to: entry).filter { !$0.isPlain }.compactMap { action in
      text(of: action, entry: entry, html: html, markdown: markdown).map {
        ClipOption(title: action.title(for: entry), text: $0)
      }
    }
  }

  /// Returns the text `action` pastes for `entry`: a quote is a code block when its HTML is monospaced (see
  /// `HTMLCode`), a pull request comment quoted with its author.
  private static func text(of action: ClipPasteAction, entry: ClipboardEntry, html: String?, markdown: String?)
    -> String?
  {
    switch action {
    case .link: return ClipMarkdown.link(entry)
    case .markdown: return markdown ?? MarkdownTable.markdown(tsv: entry.text)
    case .codeBlock: return TerminalLog.markdown(entry.text)
    case .quote:
      if let comment = entry.comment {
        return ClipMarkdown.commentQuote(comment, pullRequest: entry.pullRequest, url: entry.text)
      }
      guard let source = entry.source else {
        return nil
      }
      if html.map(HTMLCode.isMonospaced(html:)) == true {
        return ClipMarkdown.codeQuote(entry.text, source: source)
      }
      return ClipMarkdown.quote(markdown ?? entry.text, source: source)
    case .quoteAsCode: return entry.source.map { ClipMarkdown.codeQuote(entry.text, source: $0) }
    case .unwrapped: return TerminalLog.unwrapped(entry.text)
    case .csv: return CSVTable.csv(html: html, text: entry.text)
    case .plainQuote, .plainCodeBlock, .inlineCode, .details: return action.plainText(entry.text)
    case .richCode: return nil
    }
  }
}

/// The git commit a copied SHA names, looked up in the repository it was copied from.
public struct ClipCommit: Hashable, Sendable, Codable {
  public var sha: String
  public var subject: String
  public var author: String
  /// ISO 8601 date of its authoring.
  public var date: String?
  /// `owner/name` of its GitHub repository, nil for another remote.
  public var repository: String?

  public init(sha: String, subject: String, author: String, date: String?, repository: String?) {
    self.sha = sha
    self.subject = subject
    self.author = author
    self.date = date
    self.repository = repository
  }

  /// Reads the commit of `git log -1 --format=%H%x00%s%x00%an%x00%aI`, its repository from the `remote` URL, nil
  /// without one.
  public init?(log: String, remote: String?) {
    let fields = log.trimmingCharacters(in: .newlines).components(separatedBy: "\u{0}")
    guard fields.count >= 3, !fields[0].isEmpty else {
      return nil
    }
    self.init(
      sha: fields[0], subject: fields[1], author: fields[2], date: fields.count > 3 ? fields[3] : nil,
      repository: remote.flatMap(Self.gitHubRepository))
  }

  /// Returns `text` when it is only a SHA, 7 to 40 hexadecimal digits, surrounding whitespace aside.
  public static func sha(in text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.wholeMatch(of: #/[0-9a-f]{7,40}/#) != nil ? trimmed : nil
  }

  /// Returns `owner/name` of a GitHub `remote` URL, SSH or HTTPS, nil for another host.
  public static func gitHubRepository(remote: String) -> String? {
    let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
    guard
      let match = trimmed.wholeMatch(
        of: #/(?:git@github\.com:|ssh://git@github\.com/|https://github\.com/)([\w.-]+)/([\w.-]+?)(?:\.git)?/?/#)
    else {
      return nil
    }
    return "\(match.1)/\(match.2)"
  }

  /// URL of the commit on GitHub, nil outside GitHub.
  public var url: String? { repository.map { "https://github.com/\($0)/commit/\(sha)" } }

  /// `owner/name@abc1234`, or the short SHA outside GitHub.
  public var reference: String {
    let short = String(sha.prefix(7))
    return repository.map { "\($0)@\(short)" } ?? short
  }
}

extension ClipMarkdown {
  /// Returns a link to the commit titled after its subject and reference, nil outside GitHub.
  public static func commitLink(_ commit: ClipCommit) -> String? {
    return commit.url.map { Markdown.link(title: "\(commit.subject) (\(commit.reference))", url: $0) }
  }
}
