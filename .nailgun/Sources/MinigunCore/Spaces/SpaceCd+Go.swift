import Foundation

/// What `space cd` offers besides its folders: in its Files tab, going to the folder picked (the shell's `cd`, or with
/// `--switch` its terminal in Herdr), one of its folders or opening one of its files; in its Agents tab, focusing one
/// of the spaces' Herdr terminals or resuming one of their agent sessions no terminal runs anymore.
extension SpaceCd {
  /// Where to go.
  public enum Go: Equatable, Sendable {
    /// The shell goes to the folder.
    case cd(String)
    /// Herdr shows the folder: its terminal there focused, else a new tab there.
    case show(String)
    /// The file opens in the editor (`nailgun open`), the shell going to its folder.
    case open(String)
    /// Herdr focuses the terminal.
    case focus(SpaceHerdr.Member)
    /// A new tab of the space's Herdr space reopens the session.
    case resume(AgentSession)

    /// Whether it acts in Herdr rather than in the shell or the editor.
    public var actsInHerdr: Bool {
      switch self {
      case .cd, .open: return false
      case .show, .focus, .resume: return true
      }
    }
  }

  /// A row of the Agents or Panes tab: a terminal to focus or a session to resume, and its space.
  public struct Agent: Equatable, Sendable {
    public var space: Space
    public var go: Go

    /// Whether it is an agent: a session, or a terminal reporting an agent's status; else a pane, e.g. a shell.
    public var isAgent: Bool {
      if case .focus(let member) = go {
        return member.terminal.status != nil
      }
      return true
    }
  }

  /// The tabs of the terminals and sessions beside a `cd` picker's own: the agents, then the other panes.
  public static let agentTabs: [(title: String, keeps: @Sendable (Agent) -> Bool)] = [
    ("Agents", { $0.isAgent }), ("Panes", { !$0.isAgent }),
  ]

  /// Returns `tabs` with the number of their rows in their titles, e.g. `Jira (3)`.
  public static func counted(_ tabs: [PickerTab]) -> [PickerTab] {
    return tabs.map { tab in
      var counted = tab
      counted.title = "\(tab.title) (\(tab.searchOnlyFrom ?? tab.items.count))"
      return counted
    }
  }

  /// Returns the Files tab of the folder `choice` of `space` (its root at 0): the folder itself first (`show` when
  /// `switching`, else `cd`), then the folders and files git knows of under it (under each repository for the root),
  /// tracked or untracked and not ignored, in path order.
  public static func files(
    from choice: Choice, rootChoice: Bool, of space: Space, switching: Bool, git: Git = runGit
  ) -> [Go] {
    let go: (String) -> Go = { switching ? .show($0) : .cd($0) }
    let folders = rootChoice ? space.config.repositories.map { space.path + "/" + $0.path } : [choice.path]
    let under = folders.flatMap { folder -> [Go] in
      let listed = git(["ls-files", "--cached", "--others", "--exclude-standard"], folder) ?? ""
      let entries = tree(of: listed.split(separator: "\n").map(String.init)).map { entry in
        entry.hasSuffix("/") ? go(folder + "/" + entry.dropLast()) : .open(folder + "/" + entry)
      }
      return (folder == choice.path ? [] : [go(folder)]) + entries
    }
    return [go(choice.path)] + under
  }

  /// Returns the files of `paths` (relative, as `git ls-files` lists them) with their folders, each folder ending with
  /// `/`, in path order, a folder before what it holds.
  public static func tree(of paths: [String]) -> [String] {
    var entries = Set(paths.filter { !$0.isEmpty })
    for path in paths {
      var parts = path.split(separator: "/").dropLast()
      while !parts.isEmpty, entries.insert(parts.joined(separator: "/") + "/").inserted {
        parts = parts.dropLast()
      }
    }
    return entries.sorted()
  }

  /// Returns the Agents tab of `spaces`: their Herdr terminals, space by space (those with a folder under `folder`
  /// when given), then their sessions recorded there that no terminal runs (`running`, by session key), latest first.
  public static func agents(
    of spaces: [Space], herdr: SpaceHerdr?, running: [String: String], folder: String? = nil
  ) -> [Agent] {
    let under = { (path: String) in folder.map { path == $0 || path.hasPrefix($0 + "/") } ?? true }
    let terminals = spaces.flatMap { space in
      (herdr?.members(of: space) ?? []).filter { member in folder.map { inside(member, $0) } ?? true }.map {
        Agent(space: space, go: .focus($0))
      }
    }
    let sessions = SpaceResume.entries(spaces).filter { running[$0.session.key] == nil && under($0.session.cwd) }
    return terminals + sessions.map { Agent(space: $0.space, go: .resume($0.session)) }
  }

  /// Returns the picker row of `go` in `space`: a folder or file under `base` (the folder picked) by its path from
  /// there.
  public static func label(_ go: Go, in space: Space, base: String? = nil, now: Date = Date()) -> String {
    switch go {
    case .cd(let path), .show(let path), .open(let path):
      if let base, path.hasPrefix(base + "/") {
        let relative = path.dropFirst(base.count + 1)
        if case .open = go {
          return "  " + relative
        }
        return "▸ " + relative + "/"
      }
      switch go {
      case .show: return "⏎ Show \(Paths.abbreviate(path)) in Herdr"
      case .open: return "  " + Paths.abbreviate(path)
      default: return "⏎ cd \(Paths.abbreviate(path))"
      }
    case .focus(let member):
      let folder = member.terminal.folder.map { SpaceResume.relativeFolder($0, in: space) } ?? ""
      return "→ " + member.line + (folder.isEmpty ? "" : " · " + folder)
    case .resume(let session):
      let entry = SpaceResume.Entry(space: space, session: session)
      return "↻ Resume " + SpaceResume.label(entry, withSpace: false, running: false, now: now)
    }
  }

  /// Returns the row of `agent` in the Agents tab, its space's name first when `withSpace`.
  public static func label(_ agent: Agent, withSpace: Bool, now: Date = Date()) -> String {
    let row = label(agent.go, in: agent.space, now: now)
    guard withSpace else {
      return row
    }
    let lead = row.hasPrefix("↻ Resume ") ? 9 : 2
    return String(row.prefix(lead)) + agent.space.displayName + ": " + row.dropFirst(lead)
  }
}
