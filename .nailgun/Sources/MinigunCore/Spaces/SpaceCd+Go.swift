import Foundation

/// What `space cd` offers once a folder is picked: going there (the shell's `cd`, or with `--switch` its terminal in
/// Herdr), else one of the space's Herdr terminals in it, else one of its agent sessions no terminal runs anymore.
extension SpaceCd {
  /// Where to go from a picked folder.
  public enum Go: Equatable, Sendable {
    /// The shell goes to the folder.
    case cd(String)
    /// Herdr shows the folder: its terminal there focused, else a new tab there.
    case show(String)
    /// Herdr focuses the terminal.
    case focus(SpaceHerdr.Member)
    /// A new tab of the space's Herdr space reopens the session.
    case resume(AgentSession)
  }

  /// Returns where to go from the folder `choice` of `space` (its root at 0): the folder itself first (`show` when
  /// `switching`, else `cd`), then the terminals of the space in it (any for the root), then its sessions recorded in
  /// it that no terminal runs (`running`, by session key), latest first, then its `directories`, to search.
  public static func goes(
    from choice: Choice, rootChoice: Bool, of space: Space, herdr: SpaceHerdr?, running: [String: String],
    switching: Bool, directories: [String] = []
  ) -> [Go] {
    let go: (String) -> Go = { switching ? .show($0) : .cd($0) }
    let members = (herdr?.members(of: space) ?? []).filter { rootChoice || inside($0, choice.path) }
    let sessions = SpaceResume.entries([space]).map(\.session).filter {
      running[$0.key] == nil && (rootChoice || $0.cwd == choice.path || $0.cwd.hasPrefix(choice.path + "/"))
    }
    return [go(choice.path)] + members.map(Go.focus) + sessions.map(Go.resume)
      + directories.filter { $0 != choice.path }.map(go)
  }

  /// Returns the folders of `paths` (files relative to a folder, as `git ls-files` lists them) and their parents,
  /// relative to that folder, sorted.
  public static func directories(of paths: [String]) -> [String] {
    var folders: Set<String> = []
    for path in paths {
      var parts = path.split(separator: "/").dropLast()
      while !parts.isEmpty, folders.insert(parts.joined(separator: "/")).inserted {
        parts = parts.dropLast()
      }
    }
    return folders.sorted()
  }

  /// Returns the folders under the folder `choice` of `space` (under each of its repos for its root) holding files
  /// git tracks or would (untracked, not ignored), as absolute paths.
  public static func directories(
    from choice: Choice, rootChoice: Bool, of space: Space, git: Git = runGit
  ) -> [String] {
    let folders = rootChoice ? space.config.repos.map { space.path + "/" + $0.path } : [choice.path]
    return folders.flatMap { folder -> [String] in
      let listed = git(["ls-files", "--cached", "--others", "--exclude-standard"], folder) ?? ""
      let inside = folder == choice.path ? [] : [folder]
      return inside
        + directories(of: listed.split(separator: "\n").map(String.init)).map { folder + "/" + $0 }
    }
  }

  /// Returns the picker row of `go` in `space`: a folder under `base` (the folder picked) by its path from there.
  public static func label(_ go: Go, in space: Space, base: String? = nil, now: Date = Date()) -> String {
    switch go {
    case .cd(let path), .show(let path):
      if let base, path.hasPrefix(base + "/") {
        return "▸ " + path.dropFirst(base.count + 1) + "/"
      }
      return if case .cd = go { "⏎ cd \(Paths.abbreviate(path))" } else { "⏎ Show \(Paths.abbreviate(path)) in Herdr" }
    case .focus(let member):
      let folder = member.terminal.folder.map { SpaceResume.relativeFolder($0, in: space) } ?? ""
      return "→ " + member.line + (folder.isEmpty ? "" : " · " + folder)
    case .resume(let session):
      let entry = SpaceResume.Entry(space: space, session: session)
      return "↻ Resume " + SpaceResume.label(entry, withSpace: false, running: false, now: now)
    }
  }
}
