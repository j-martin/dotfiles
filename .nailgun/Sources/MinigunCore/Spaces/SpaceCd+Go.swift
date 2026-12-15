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
  /// it that no terminal runs (`running`, by session key), latest first.
  public static func goes(
    from choice: Choice, rootChoice: Bool, of space: Space, herdr: SpaceHerdr?, running: [String: String],
    switching: Bool
  ) -> [Go] {
    let folder: Go = switching ? .show(choice.path) : .cd(choice.path)
    let members = (herdr?.members(of: space) ?? []).filter { rootChoice || inside($0, choice.path) }
    let sessions = SpaceResume.entries([space]).map(\.session).filter {
      running[$0.key] == nil && (rootChoice || $0.cwd == choice.path || $0.cwd.hasPrefix(choice.path + "/"))
    }
    return [folder] + members.map(Go.focus) + sessions.map(Go.resume)
  }

  /// Returns the picker row of `go` in `space`.
  public static func label(_ go: Go, in space: Space, now: Date = Date()) -> String {
    switch go {
    case .cd(let path):
      return "⏎ cd \(Paths.abbreviate(path))"
    case .show(let path):
      return "⏎ Show \(Paths.abbreviate(path)) in Herdr"
    case .focus(let member):
      let folder = member.terminal.folder.map { SpaceResume.relativeFolder($0, in: space) } ?? ""
      return "→ " + member.line + (folder.isEmpty ? "" : " · " + folder)
    case .resume(let session):
      let entry = SpaceResume.Entry(space: space, session: session)
      return "↻ Resume " + SpaceResume.label(entry, withSpace: false, running: false, now: now)
    }
  }
}
