import Foundation

/// What `space resume` offers and reopens: the agent sessions recorded in the spaces, see `AgentSession`.
public enum SpaceResume {
  /// A recorded session and the space it belongs to.
  public struct Entry: Equatable, Sendable {
    public var space: Space
    public var session: AgentSession

    /// Returns an entry.
    public init(space: Space, session: AgentSession) {
      self.space = space
      self.session = session
    }
  }

  /// Returns the sessions of `spaces`, latest first, those without a date last in their space's order.
  public static func entries(_ spaces: [Space]) -> [Entry] {
    let entries = spaces.flatMap { space in space.config.sessions.map { Entry(space: space, session: $0) } }
    return entries.enumerated().sorted { left, right in
      let leftDate = left.element.session.updated ?? .distantPast
      let rightDate = right.element.session.updated ?? .distantPast
      return leftDate != rightDate ? leftDate > rightDate : left.offset < right.offset
    }.map(\.element)
  }

  /// Returns the sessions `space resume --last` reopens: those open when its Herdr space was last seen, but the ones a
  /// live terminal still runs (`running`).
  public static func last(of space: Space, running: [String: String]) -> [AgentSession] {
    return space.config.sessions.filter { $0.open && running[$0.key] == nil }
  }

  /// Returns the address of the live terminal running each session, by key, from their `jm.session` labels.
  public static func running(_ terminals: [SessionTerminal]) -> [String: String] {
    var running: [String: String] = [:]
    for terminal in terminals {
      if let session = terminal.session, let address = terminal.address {
        running[session] = address
      }
    }
    return running
  }

  /// Returns the picker row of `entry`: its tool and title, then its directory within the space, when it last ran, and
  /// whether a terminal runs it; `withSpace` starts it with the space's name.
  public static func label(_ entry: Entry, withSpace: Bool, running: Bool, now: Date = Date()) -> String {
    var parts = [entry.session.shown]
    let directory = relativeDirectory(entry.session.cwd, in: entry.space)
    if !directory.isEmpty {
      parts.append(directory)
    }
    if let updated = entry.session.updated {
      parts.append(RelativeTime.ago(updated, now: now))
    }
    if running {
      parts.append("running")
    }
    let row = parts.joined(separator: " · ")
    return withSpace ? "\(entry.space.displayName): \(row)" : row
  }

  /// Returns the directory to resume `session` in: its own when it still exists, else the space's root.
  public static func directory(of session: AgentSession, in space: Space, exists: (String) -> Bool) -> String {
    return exists(session.cwd) ? session.cwd : space.root
  }

  /// Returns the program of the Herdr terminal resuming `session`: its resume command, then zsh.
  public static func program(_ session: AgentSession, shell: String) -> [String] {
    return SpaceRun.program(command: session.resumeCommand, shell: shell)
  }

  static func relativeDirectory(_ cwd: String, in space: Space) -> String {
    guard cwd.hasPrefix(space.path + "/") else {
      return cwd == space.path ? "" : Paths.abbreviate(cwd)
    }
    return String(cwd.dropFirst(space.path.count + 1))
  }
}
