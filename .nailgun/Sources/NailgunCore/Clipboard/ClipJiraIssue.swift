import Foundation

/// The Atlassian settings, the `atlassian` key of the settings: the `url` of the Jira site, e.g.
/// `https://example.atlassian.net`, the `projects` whose bare issue keys, e.g. `ABC-123`, are Jira clips, the
/// `confluencePath` of the Confluence pages on the same site, `/wiki` by default, and the `ignoredStatuses` whose
/// issues `nailgun sync jira` gives no reminder, case ignored. The issues are looked up with the `jira` keyring service.
public struct AtlassianSettings: Equatable, Sendable, Decodable {
  public var url: String
  public var projects: [String]
  public var confluencePath: String
  public var ignoredStatuses: [String]

  public static let defaultConfluencePath = "/wiki"

  /// Whether a Jira site URL is configured (`atlassian.url` is non-empty).
  public var isConfigured: Bool {
    return !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  public init(
    url: String = "", projects: [String] = [], confluencePath: String = defaultConfluencePath,
    ignoredStatuses: [String] = []
  ) {
    self.url = url
    self.projects = projects
    self.confluencePath = confluencePath
    self.ignoredStatuses = ignoredStatuses
  }

  private enum CodingKeys: String, CodingKey {
    case url, projects, confluencePath, ignoredStatuses
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
    projects = try container.decodeIfPresent([String].self, forKey: .projects) ?? []
    confluencePath =
      try container.decodeIfPresent(String.self, forKey: .confluencePath) ?? Self.defaultConfluencePath
    ignoredStatuses = try container.decodeIfPresent([String].self, forKey: .ignoredStatuses) ?? []
  }

  /// Whether a Jira site is set, without which no clip is a Jira or Confluence clip.
  public var hasSite: Bool {
    return !url.isEmpty
  }
}

/// The Jira issue a copied URL or issue key refers to, with what its lookup found.
public struct ClipJiraIssue: Hashable, Sendable, Codable {
  public var key: String
  /// Its browse URL.
  public var url: String
  public var summary: String?
  public var status: String?
  /// Display name of its assignee.
  public var assignee: String?

  public init(key: String, url: String, summary: String? = nil, status: String? = nil, assignee: String? = nil) {
    self.key = key
    self.url = url
    self.summary = summary
    self.status = status
    self.assignee = assignee
  }

  nonisolated(unsafe) private static let keyPattern = /([A-Z][A-Z0-9_]+)-[1-9][0-9]*/

  /// Its summary, its key until it is looked up.
  public var title: String {
    return summary.flatMap { $0.isEmpty ? nil : $0 } ?? key
  }

  /// Returns the issue `text` refers to, nil for another text: a bare key of one of the `projects`, a browse URL of
  /// the Jira site, or one of its board URLs with a `selectedIssue`.
  public static func parse(_ text: String, config: AtlassianSettings) -> ClipJiraIssue? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let match = text.wholeMatch(of: keyPattern) {
      return config.projects.contains(String(match.output.1)) ? issue(text, config: config) : nil
    }
    let site = JiraReminders.issueURL(baseURL: config.url, key: "")
    let base = String(site.dropLast("/browse/".count))
    guard !config.url.isEmpty, text.hasPrefix(base + "/"), let components = URLComponents(string: text) else {
      return nil
    }
    let candidates = [
      text.hasPrefix(site) ? components.path.split(separator: "/").last.map(String.init) : nil,
      components.queryItems?.first { $0.name == "selectedIssue" }?.value,
    ]
    guard let key = candidates.compactMap({ $0 }).first(where: { $0.wholeMatch(of: keyPattern) != nil }) else {
      return nil
    }
    return issue(key, config: config)
  }

  private static func issue(_ key: String, config: AtlassianSettings) -> ClipJiraIssue {
    return ClipJiraIssue(key: key, url: JiraReminders.issueURL(baseURL: config.url, key: key))
  }

  /// Returns it with the summary, status and assignee of the looked up `issue`.
  public func with(_ issue: JiraIssue) -> ClipJiraIssue {
    var copy = self
    copy.summary = issue.summary
    copy.status = issue.status.isEmpty ? nil : issue.status
    copy.assignee = issue.assignee.isEmpty ? nil : issue.assignee
    return copy
  }

  /// Its key, status and assignee, as known, e.g. `ABC-1 · In Progress · Someone`.
  public var reference: String {
    return [key, status, assignee.map { "@" + $0 }].compactMap { $0 }.joined(separator: " · ")
  }

  /// Returns the preview of the clipboard picker: its title, its reference, then its URL.
  public var preview: String {
    return [title, reference, url].joined(separator: "\n\n")
  }
}
