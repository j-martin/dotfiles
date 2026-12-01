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
public struct GitHubPullRequestURL: Equatable, Sendable {
  public var owner: String
  public var repository: String
  public var number: Int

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
    return GitHubPullRequestURL(owner: String(match.1), repository: String(match.2), number: number)
  }

  /// Path of the pull request in GitHub's REST API.
  public var apiPath: String { "repos/\(owner)/\(repository)/pulls/\(number)" }
}

/// Markdown made of clips and what is known about them.
public enum ClipMarkdown {
  /// Returns a link to a pull request titled after it and its reference: `[Title (owner/name#42)](url)`.
  public static func pullRequestLink(_ pullRequest: ClipPullRequest, url: String) -> String {
    return Markdown.link(
      title: "\(pullRequest.title) (\(pullRequest.reference))", url: url.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  /// Returns a link to `source` titled after it.
  public static func pageLink(_ source: ClipSource) -> String {
    return Markdown.link(title: source.title, url: source.url)
  }

  /// Returns a link to `source` then `text` quoted below it.
  public static func quote(_ text: String, source: ClipSource) -> String {
    return Markdown.link(title: source.title, url: source.url) + "\n\n" + Markdown.quote(text)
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

/// The ways to paste a clip, shown under its preview, matching the shortcuts of the clipboard picker.
public enum ClipOptions {
  /// Returns the options of the text clip `entry`, `html` being the content of its HTML file: ⌘M as a Markdown link
  /// for a pull request or a page URL, else as Markdown for a rich text or a table, ⌘T as CSV for a table, and ⌘L
  /// quoted under the link to its page. Parses HTML: not on the main thread for large ones.
  public static func options(for entry: ClipboardEntry, html: String?) -> [ClipOption] {
    guard entry.isText, !entry.redacted else {
      return []
    }
    var options: [ClipOption] = []
    let markdown = html.flatMap(HTMLMarkdown.markdown(html:))
    if let pullRequest = entry.pullRequest {
      options.append(
        ClipOption(
          title: "⌘M pastes as Markdown link", text: ClipMarkdown.pullRequestLink(pullRequest, url: entry.text)))
    } else if entry.isPageURL, let source = entry.source {
      options.append(ClipOption(title: "⌘M pastes as Markdown link", text: ClipMarkdown.pageLink(source)))
    } else if let converted = markdown ?? MarkdownTable.markdown(tsv: entry.text) {
      options.append(ClipOption(title: "⌘M pastes as Markdown", text: converted))
    }
    if entry.hasTable, let csv = CSVTable.csv(html: html, text: entry.text) {
      options.append(ClipOption(title: "⌘T pastes as CSV", text: csv))
    }
    if entry.canQuote, let source = entry.source {
      options.append(
        ClipOption(title: "⌘L quotes with its page", text: ClipMarkdown.quote(markdown ?? entry.text, source: source)))
    }
    return options
  }
}
