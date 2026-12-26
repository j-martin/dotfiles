import Foundation

/// The PRs, tickets and context URLs `space cd` offers in their own tabs, opened in the browser, the PRs and tickets
/// with their details under the list.
extension SpaceCd {
  /// A PR, a ticket or a context URL of a space.
  public struct Link: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
      case pullRequest, ticket, context
    }

    public var space: Space
    public var kind: Kind
    public var url: String
    /// Its row, without its space's name.
    public var label: String
    /// The ticket, for a ticket.
    public var task: SpaceTask?
  }

  /// The tabs of the links beside a `cd` picker's own, after the terminals': the PRs, the tickets, then the other URLs.
  public static let linkTabs: [(title: String, kind: Link.Kind)] = [
    ("GitHub", .pullRequest), ("Jira", .ticket), ("Links", .context),
  ]

  /// The key merging the PR highlighted (⌃E, ⌘E in nailgun's picker): ⌃M is ⏎ in a terminal.
  public static let mergeKey = PromptKey(key: "e", title: "merge")
  /// On a repository of the Repositories tab: goes there at once, as ⏎ on the first row of its Files tab does.
  public static let goThereKey = PromptKey(key: "g", title: "goes there at once")
  /// The one key making something new in its tab (⌃N, ⌘N in nailgun's picker), even an empty one: a space, a
  /// repository of the space, an agent in it.
  public static func newKey(_ title: String) -> PromptKey {
    return PromptKey(key: "n", title: title, withoutRow: true)
  }
  /// On every tab: opens the root of the space (⌃R, ⌘R in nailgun's picker), the Worktrees tab listing only its
  /// worktrees.
  public static let spaceRootKey = PromptKey(key: "r", title: "opens the space's root", withoutRow: true)

  /// On every tab: copies the absolute path of what is highlighted, a space, a worktree, a file or an agent's
  /// directory, or its URL, a PR's, a ticket's or a link's (⌃Y, ⌘Y in nailgun's picker), staying in the picker.
  public static let copyKey = PromptKey(key: "y", title: "copies its path or URL")

  /// Returns the path `go` leads to, an agent's directory for a terminal or a session; nil when it has none.
  public static func path(of go: Go) -> String? {
    switch go {
    case .cd(let path), .show(let path), .open(let path): return path
    case .focus(let member): return member.terminal.directory
    case .resume(let session): return session.cwd
    }
  }

  /// The key removing what is highlighted (⌃D, ⌘D in nailgun's picker): a space, a worktree, or suspending an agent.
  public static func deleteKey(_ title: String) -> PromptKey {
    return PromptKey(key: "d", title: title)
  }

  /// Returns the row of the worktree `repository` of `space` in the Worktrees tab: its repository and branch, e.g.
  /// `infra ⎇ feat/PLT-1/fix-login`, `(detached)` when on none.
  public static func worktreeLabel(_ repository: SpaceRepository, in space: Space) -> String {
    let name = (repository.repository as NSString).lastPathComponent
    let branch = SpaceGit.branch(at: space.path + "/" + repository.path) ?? repository.branch ?? "(detached)"
    return "\(name)  ⎇ \(branch)"
  }

  /// Returns the keys of a tab of links of `kind`: merging a PR, transitioning a ticket.
  public static func keys(of kind: Link.Kind) -> [PromptKey] {
    switch kind {
    case .pullRequest: return [mergeKey]
    case .ticket: return [PromptKey(key: "t", title: "transition")]
    case .context: return []
    }
  }

  /// Returns the PRs, tickets and context URLs of `spaces`, space by space, a ticket without its URL in `space.yaml`
  /// taking it from `url` (its tracker's), left out when it has none.
  public static func links(of spaces: [Space], url: (SpaceTask) -> String?) -> [Link] {
    return spaces.flatMap { space -> [Link] in
      let prs = space.config.prs.map { pr in
        Link(space: space, kind: .pullRequest, url: pr.url, label: label(of: pr))
      }
      let tickets = space.tickets.compactMap { key -> Link? in
        let task = space.config.tasks.first { $0.key == key } ?? SpaceTask(key: key)
        guard let address = task.url ?? url(task) else {
          return nil
        }
        let row = [key, task.status, task.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return Link(space: space, kind: .ticket, url: address, label: row, task: task)
      }
      let contexts = space.config.contexts.compactMap { context -> Link? in
        guard let address = context.url, !space.config.prs.contains(where: { $0.url == address }) else {
          return nil
        }
        let row = context.note.map { "\($0) · \(address)" } ?? address
        return Link(space: space, kind: .context, url: address, label: row)
      }
      return prs + tickets + contexts
    }
  }

  /// Returns the row of `pr`: its repository and number, state and title, e.g. `api#12 · open · Fix the login`.
  static func label(of pr: SpacePullRequest) -> String {
    let parts = pr.url.split(separator: "/")
    let name =
      parts.count >= 4 && parts[parts.count - 2] == "pull"
      ? "\(parts[parts.count - 3])#\(parts[parts.count - 1])" : pr.url
    return [name, pr.state, pr.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
  }

  /// Returns the row of `link` in its tab, its space's name first when `withSpace`.
  public static func label(_ link: Link, withSpace: Bool) -> String {
    return withSpace ? "\(link.space.displayName): \(link.label)" : link.label
  }

  /// The `gh pr view --json` fields `pullRequestText` shows.
  static let pullRequestFields =
    "number,title,state,isDraft,author,reviewDecision,mergeStateStatus,headRefName,baseRefName,additions,deletions,"
    + "changedFiles,createdAt,updatedAt,body"

  /// Returns what the picker shows of the PR at `url`, from `gh pr view`; the failure, when it fails.
  public static func pullRequestDetails(_ url: String) -> String {
    do {
      return pullRequestText(from: try Shell.run("gh", ["pr", "view", url, "--json", pullRequestFields]))
    } catch {
      return "Could not read \(url): \(error)"
    }
  }

  /// Returns the title, state, review, branches, size and dates of the PR in `data` (`gh pr view --json`), a line
  /// each, then its description.
  public static func pullRequestText(from data: Data) -> String {
    let pr = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    let text = { (field: String) in (pr[field] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    let number = { (field: String) in (pr[field] as? Int).map(String.init) }
    let author = (pr["author"] as? [String: Any])?["login"] as? String
    var state = [text("state")?.lowercased()].compactMap { $0 }
    if pr["isDraft"] as? Bool == true {
      state.append("draft")
    }
    state += [text("reviewDecision"), text("mergeStateStatus").map { "merge \($0.lowercased())" }].compactMap { $0 }
    let lines = [
      "#\(number("number") ?? "?"): \(text("title") ?? "")",
      state.joined(separator: " · "),
      author.map { "Author: \($0)" },
      text("headRefName").map { "Branch: \($0) → \(text("baseRefName") ?? "?")" },
      number("changedFiles").map { "\($0) files, +\(number("additions") ?? "0") −\(number("deletions") ?? "0")" },
      [text("createdAt").map { "Created \($0.prefix(10))" }, text("updatedAt").map { "updated \($0.prefix(10))" }]
        .compactMap { $0 }.joined(separator: ", "),
    ].compactMap { $0 }.filter { !$0.isEmpty }
    var result = lines.joined(separator: "\n")
    if let body = text("body") {
      result += "\n\n" + body.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return result
  }

  /// Opens `url` in the browser.
  public static func openURL(_ url: String) throws {
    #if os(macOS)
      _ = try Shell.run("open", [url])
    #else
      _ = try Shell.run("xdg-open", [url])
    #endif
  }
}
