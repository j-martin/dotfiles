import AppKit
import NailgunCore
import NailgunHerdr
import NailgunKit

/// Adds to the text clips what they refer to, in the background once recorded: the GitHub pull request of a copied
/// pull request URL, the Jira issue of a copied Jira URL or issue key and the Confluence page of a Confluence URL (see
/// `AtlassianSettings`), the commit of a SHA
/// copied in Herdr, from the repository of its focused pane, and the page the text was copied from, e.g. the active
/// browser tab.
final class ClipboardEnricher {
  private let contexts: AppContexts
  private let monitor: ClipboardMonitor
  private let queue = DispatchQueue(label: "nailgun.clipboard.enricher")
  private let herdr = HerdrClient { message, level in Output.log(message, level: level, logger: "clipboard") }
  /// Pull requests are looked up again after 5 minutes, e.g. to show they were merged.
  private var cache = PullRequestCache(lifetime: 5 * 60)
  /// Most pull request clips refreshed when a picker opens.
  private static let maxRefreshed = 30
  /// Returns the Jira settings, nil without them.
  private let jiraConfig: () -> AtlassianSettings?
  /// The Jira client, made from the keyring on `queue` the first time an issue is looked up.
  private var jira: JiraClient?

  /// - Parameter jiraConfig: Returns the Jira settings, read on the main thread for each copy.
  init(contexts: AppContexts, monitor: ClipboardMonitor, jiraConfig: @escaping () -> AtlassianSettings?) {
    self.contexts = contexts
    self.monitor = monitor
    self.jiraConfig = jiraConfig
  }

  /// Adds its Confluence page to each text clip of the history that is a Confluence URL without it, e.g. copied before
  /// Confluence pages were recognized.
  func annotateConfluencePages() {
    guard let config = jiraConfig() else {
      return
    }
    for entry in monitor.history.entries where entry.confluence == nil && entry.jiraIssue == nil && entry.isURL {
      if let page = ClipConfluencePage.parse(entry.text, config: config) {
        monitor.annotate(text: entry.text) { $0.confluence = page }
      }
    }
  }

  /// Looks up what the text clip `entry`, just copied, refers to, and adds it to its history entry: the page it was
  /// copied from, unless already known, its URL included when copied from the address bar, and the pull request of a
  /// pull request URL, and the Jira issue of a Jira URL or issue key.
  func enrich(_ entry: ClipboardEntry) {
    if let pullRequest = GitHubPullRequestURL.parse(entry.text) {
      resolve(pullRequest, text: entry.text)
      resolveComment(pullRequest, text: entry.text)
    } else if let config = jiraConfig(), let issue = ClipJiraIssue.parse(entry.text, config: config) {
      monitor.annotate(text: entry.text) { $0.jiraIssue = issue }
      resolve(issue, text: entry.text)
    } else if let config = jiraConfig(), let page = ClipConfluencePage.parse(entry.text, config: config) {
      monitor.annotate(text: entry.text) { $0.confluence = page }
    }
    if entry.source != nil {
      return
    }
    if let sha = ClipCommit.sha(in: entry.text), NSWorkspace.shared.frontmostApplication?.localizedName == "Herdr" {
      resolveCommit(sha, text: entry.text)
      return
    }
    guard let window = Window.focused() else {
      return
    }
    let contexts = self.contexts
    let text = entry.text
    queue.async { [weak self] in
      // Editors and terminals give file paths and directories, not pages.
      guard let context = contexts.context(of: window), let url = context.url, url.hasPrefix("http") else {
        return
      }
      let source = ClipSource(title: context.title, url: url)
      DispatchQueue.main.async {
        self?.monitor.annotate(text: text) { $0.source = source }
      }
    }
  }

  /// Adds the pull request of `url` to the entry of `text`: the cached one when fresh, else fetched in the background.
  private func resolve(_ url: GitHubPullRequestURL, text: String) {
    if let pullRequest = cache.fresh(url.apiPath, now: Date()) {
      monitor.annotate(text: text) { $0.pullRequest = pullRequest }
      return
    }
    queue.async { [weak self] in
      let pullRequest = Self.fetch(url.apiPath)
      DispatchQueue.main.async {
        guard let self, let pullRequest else {
          return
        }
        self.cache.store(pullRequest, key: url.apiPath, now: Date())
        self.monitor.annotate(text: text) { $0.pullRequest = pullRequest }
      }
    }
  }

  /// Looks up the Jira `issue` in the background, and adds its summary, status and assignee to the entry of `text`.
  private func resolve(_ issue: ClipJiraIssue, text: String) {
    queue.async { [weak self] in
      guard let self else {
        return
      }
      do {
        if self.jira == nil {
          self.jira = try JiraClient.fromKeyring(
            get: { try Keyring.get(service: $0, account: $1) },
            send: { try HTTP.request($0, $1, headers: $2, json: $3) })
        }
        guard let jira = self.jira else {
          return
        }
        let found = issue.with(try jira.issue(issue.key))
        DispatchQueue.main.async {
          self.monitor.annotate(text: text) { $0.jiraIssue = found }
        }
      } catch {
        Output.log("Could not look up the Jira issue \(issue.url): \(error)", level: "info", logger: "clipboard")
      }
    }
  }

  /// Looks up the commit `sha` in the git repository of the focused Herdr pane, and adds it to the entry of `text`;
  /// nothing when the pane is not in a repository or the SHA is not one of its commits.
  private func resolveCommit(_ sha: String, text: String) {
    queue.async { [weak self] in
      guard let self, let directory = self.herdr.focusedCwd() else {
        return
      }
      func git(_ arguments: [String]) -> String? {
        return (try? Shell.run("git", ["-C", directory] + arguments)).map { String(decoding: $0, as: UTF8.self) }
      }
      guard let log = git(["log", "-1", "--format=%H%x00%s%x00%an%x00%aI", sha + "^{commit}", "--"]),
        let commit = ClipCommit(log: log, remote: git(["remote", "get-url", "origin"]))
      else {
        return
      }
      DispatchQueue.main.async {
        self.monitor.annotate(text: text) { $0.commit = commit }
      }
    }
  }

  /// Fetches the comment `url` links to, when it does, and adds it to the entry of `text`.
  private func resolveComment(_ url: GitHubPullRequestURL, text: String) {
    guard let path = url.commentAPIPath, let reference = url.comment else {
      return
    }
    queue.async { [weak self] in
      do {
        guard let data = try GitHubClient.api().pages(path, maxPages: 1).first else {
          return
        }
        let comment = try ClipComment(apiJSON: data, reference: reference)
        DispatchQueue.main.async {
          self?.monitor.annotate(text: text) { $0.comment = comment }
        }
      } catch {
        Output.log("Could not look up the comment \(path): \(error)", level: "info", logger: "clipboard")
      }
    }
  }

  /// Returns how many of the pull request clips of `entries` are not in the cache, the most recent `maxRefreshed` at
  /// most, and fetches them again in the background, updating their entries, then calls `completion` on the main
  /// thread. Does not call it when none is stale.
  func refreshPullRequests(of entries: [ClipboardEntry], completion: @escaping () -> Void) -> Int {
    let urls = entries.filter { $0.pullRequest != nil }.prefix(Self.maxRefreshed).compactMap { entry in
      GitHubPullRequestURL.parse(entry.text).map { (path: $0.apiPath, text: entry.text) }
    }
    let stale = Set(cache.stale(urls.map(\.path), now: Date()))
    let fetched = urls.filter { stale.contains($0.path) }
    if fetched.isEmpty {
      return 0
    }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      var results = [ClipPullRequest?](repeating: nil, count: fetched.count)
      let lock = NSLock()
      DispatchQueue.concurrentPerform(iterations: fetched.count) { index in
        let pullRequest = Self.fetch(fetched[index].path)
        lock.withLock { results[index] = pullRequest }
      }
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        for (url, pullRequest) in zip(fetched, results) {
          guard let pullRequest else {
            continue
          }
          self.cache.store(pullRequest, key: url.path, now: Date())
          self.monitor.annotate(text: url.text) { $0.pullRequest = pullRequest }
        }
        completion()
      }
    }
    return Set(fetched.map(\.path)).count
  }

  /// Fetches the pull request of the API `path` with `gh`'s token, nil on failure. Blocks: not on the main thread.
  private static func fetch(_ path: String) -> ClipPullRequest? {
    do {
      guard let data = try GitHubClient.api().pages(path, maxPages: 1).first else {
        return nil
      }
      return try ClipPullRequest(apiJSON: data)
    } catch {
      Output.log("Could not look up the pull request \(path): \(error)", level: "info", logger: "clipboard")
      return nil
    }
  }
}
