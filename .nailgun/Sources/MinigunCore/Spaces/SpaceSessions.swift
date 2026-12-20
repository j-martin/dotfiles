import Foundation

/// A live Herdr terminal, as the session recorder sees it.
public struct SessionTerminal: Equatable, Sendable {
  public var cwd: String
  /// Its `jm.space` label.
  public var space: String?
  /// Its `jm.session` label, `<tool>:<id>`.
  public var session: String?
  /// Its Herdr address, to focus it.
  public var address: String?

  /// Returns a terminal.
  public init(cwd: String, space: String? = nil, session: String? = nil, address: String? = nil) {
    self.cwd = cwd
    self.space = space
    self.session = session
    self.address = address
  }

  /// Returns whether it belongs to `space`: labeled with it, or in its directory.
  func belongs(to space: Space) -> Bool {
    return self.space == space.path || AgentSessionFinder.isInside(cwd, [space.path])
  }
}

/// Records the agent sessions of the spaces in their `space.yaml` `sessions`, see `AgentSession`.
public enum SpaceSessions {
  /// Returns the live Herdr terminals, nil when Herdr's core is not running. A terminal running an agent whose session
  /// its process tells (see `AgentSessionProcess`) is labeled `jm.session` with it first, e.g. one started outside the
  /// shell wrappers, or resumed into another session since.
  public static func liveTerminals() -> [SessionTerminal]? {
    guard HcSocket.isAvailable, let listed = try? HcSocket.terminals(labels: [:]) else {
      return nil
    }
    return listed.map {
      var session = $0.details.labels?["jm.session"]
      if let foreground = $0.details.foreground,
        let found = AgentSessionProcess.label(argv: foreground.argv ?? [], pid: foreground.pid), found != session
      {
        do {
          try HcSocket.label($0.address, ["jm.session": found])
          session = found
        } catch {
          FileHandle.standardError.write(Data("Could not label \($0.address) with \(found): \(error)\n".utf8))
        }
      }
      return SessionTerminal(
        cwd: $0.details.liveCwd ?? $0.terminal.cwd ?? "", space: $0.details.labels?["jm.space"], session: session,
        address: $0.address)
    }
  }

  /// Records into each of `spaces` the sessions run in its directory or in its terminals (their `jm.session` labels),
  /// read once with `finder`; when some of its terminals run a session, its sessions are marked open or closed after
  /// them, else they keep their marks, so a Herdr space reopened with only a shell still knows what to resume. Returns
  /// the spaces as written.
  @discardableResult
  public static func record(
    _ spaces: [Space], store: SpaceStore, finder: AgentSessionFinder, terminals: [SessionTerminal]?
  ) throws -> [Space] {
    let labeled = spaces.map { space in
      (terminals ?? []).filter { $0.belongs(to: space) }.compactMap { terminal in
        terminal.session.flatMap { AgentSession.labeled($0, cwd: terminal.cwd) }
      }
    }
    var known: [String: Date] = [:]
    for space in spaces {
      for session in space.config.sessions {
        known[session.key] = session.updated
      }
    }
    let directories = spaces.map(\.path) + labeled.flatMap { $0.map(\.cwd) }
    let found = finder.sessions(in: Array(Set(directories)).sorted(), known: known)
    return try zip(spaces, labeled).map { space, labeled in
      let keys = Set(labeled.map(\.key))
      let mine = found.filter { AgentSessionFinder.isInside($0.cwd, [space.path]) || keys.contains($0.key) }
      let unread = labeled.filter { session in !mine.contains { $0.key == session.key } }
      return try record(mine + unread, openKeys: keys.isEmpty ? nil : keys, in: space, store: store)
    }
  }

  private static func record(_ found: [AgentSession], openKeys: Set<String>?, in space: Space, store: SpaceStore)
    throws -> Space
  {
    return try SpaceLock.with(space: space.path) {
      var current = store.load(space.path)
      let merged = AgentSession.merge(current.config.sessions, found: found, openKeys: openKeys)
      guard merged != current.config.sessions else {
        return current
      }
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      try SpaceYAML.replace(key: "sessions", with: .list(merged.map(\.value)), in: text).write(
        toFile: current.configPath, atomically: true, encoding: .utf8)
      current.config.sessions = merged
      return current
    }
  }
}
