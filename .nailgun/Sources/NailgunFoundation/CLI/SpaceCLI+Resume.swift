import Foundation

/// `space resume` and `space sessions`: the agent sessions recorded in the spaces, see `AgentSession`.
extension SpaceCLI {
  /// Runs `space resume [space] [--last] [--all]`: records the sessions of the space (the current one by default), then
  /// picks one, latest first, and reopens it in a new tab of the space's Herdr space, in its directory, labeled with it
  /// (`jm.session`) and focused; one a terminal still runs is focused instead, moved first into a new tab of the
  /// space's Herdr space when Herdr shows it in no pane. `--last` reopens, without asking, the
  /// sessions open when agents last ran in the space; `--all` picks among every space's sessions.
  static func resume(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    try requireHerdr("space resume")
    let store = SpaceStore(root: settings.root)
    let all = arguments.flag("all")
    if all, arguments.flag("last") {
      throw SpaceStore.Failure(description: "space resume takes --last or --all, not both")
    }
    let terminals = SpaceSessions.liveTerminals() ?? []
    let spaces = try SpaceSessions.record(
      all ? store.list() : [try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)], store: store,
      finder: AgentSessionFinder(), terminals: terminals)
    let running = SpaceResume.running(terminals)
    let herdr = LiveHerdr()
    if arguments.flag("last"), let space = spaces.first {
      let sessions = SpaceResume.last(of: space, running: running)
      guard !sessions.isEmpty else {
        throw SpaceStore.Failure(description: "No session to reopen in \(space.displayName)")
      }
      try reopen(sessions, in: space, herdr: herdr)
      return 0
    }
    let entries = SpaceResume.entries(spaces)
    guard !entries.isEmpty else {
      throw SpaceStore.Failure(
        description: all ? "No agent session recorded" : "No agent session recorded in \(spaces[0].displayName)")
    }
    let labels = entries.map {
      SpaceResume.label($0, withSpace: all, running: running[$0.session.key] != nil)
    }
    let picked = entries[try prompter.pickOne("Resume a session", items: labels)]
    if let address = running[picked.session.key] {
      show(running: address, of: picked.session, in: picked.space, herdr: herdr)
      return 0
    }
    if let opened = try reopen(picked.session, in: picked.space, herdr: herdr) {
      focus(terminal: opened, herdr: herdr)
    }
    printError("Resumed \(picked.session.shown) in \(picked.space.displayName)")
    return 0
  }

  /// Runs `space sessions [space] [--all] [--json]`: records then prints the sessions of the space (the current one by
  /// default, every space's with `--all`), latest first: tool, id, state, directory and title, tab separated, or as JSON.
  static func sessions(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let spaces = recordSessions(
      arguments.flag("all")
        ? store.list() : [try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)],
      store: store)
    let entries = SpaceResume.entries(spaces)
    if arguments.flag("json") {
      let rows = entries.map { entry -> [String: String] in
        [
          "space": entry.space.path, "tool": entry.session.tool, "id": entry.session.id,
          "title": entry.session.title ?? "", "cwd": entry.session.cwd, "state": entry.session.open ? "open" : "closed",
          "updated": entry.session.updated.map { ISO8601DateFormatter().string(from: $0) } ?? "",
        ]
      }
      OutputFormat.print(json: try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]))
      return 0
    }
    for entry in entries {
      let session = entry.session
      print(
        [session.tool, session.id, session.open ? "open" : "closed", session.cwd, session.title ?? ""]
          .joined(separator: "\t"))
    }
    return 0
  }

  /// Prints the sub-agents of the sessions given (`space agents subagents`).
  static func subagents(_ arguments: Arguments) throws -> Int32 {
    guard !arguments.positionals.isEmpty else {
      throw SpaceStore.Failure(description: "usage: space agents subagents <tool:id>... [--idle] [--output json|yaml]")
    }
    let found = AgentSessionFinder().subagents(of: arguments.positionals, idle: arguments.flag("idle"))
    if arguments.flag("json") {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.sortedKeys]
      OutputFormat.print(json: try encoder.encode(found))
      return 0
    }
    for subagent in found {
      print(
        [subagent.parent, subagent.id, subagent.status, subagent.agent ?? "", subagent.title ?? ""].joined(
          separator: "\t"))
    }
    return 0
  }

  /// Returns `space` with its sessions recorded, and those `space resume --last` would reopen.
  static func lastSessions(of space: Space, settings: SpacesSettings) throws -> (space: Space, sessions: [AgentSession])
  {
    let terminals = SpaceSessions.liveTerminals() ?? []
    let recorded =
      try SpaceSessions.record(
        [space], store: SpaceStore(root: settings.root), finder: AgentSessionFinder(), terminals: terminals
      ).first ?? space
    return (recorded, SpaceResume.last(of: recorded, running: SpaceResume.running(terminals)))
  }

  /// Offers to reopen the sessions of `space` open when its agents last ran (`space resume --last`), e.g. once its
  /// Herdr space is reopened; reopens them when confirmed. A prompt that cannot be asked counts as no.
  static func offerResume(_ space: Space, settings: SpacesSettings, prompter: Prompter) {
    do {
      let (recorded, sessions) = try lastSessions(of: space, settings: settings)
      guard !sessions.isEmpty else {
        return
      }
      let shown = sessions.map(\.shown).joined(separator: ", ")
      guard
        (try? prompter.confirm(
          "Resume the \(sessions.count == 1 ? "session" : "\(sessions.count) sessions") open when \(space.displayName) was last used (\(shown))?",
          default: true)) == true
      else {
        return
      }
      try reopen(sessions, in: recorded, herdr: LiveHerdr())
    } catch {
      printError("Could not resume the sessions of \(space.displayName): \(error)")
    }
  }

  /// Reopens `sessions` of `space`, each in a new tab, then focuses the last one.
  static func reopen(_ sessions: [AgentSession], in space: Space, herdr: LiveHerdr) throws {
    var opened: String?
    for session in sessions {
      opened = try reopen(session, in: space, herdr: herdr) ?? opened
    }
    if let opened {
      focus(terminal: opened, herdr: herdr)
    }
    printError("Reopened \(sessions.count) session\(sessions.count == 1 ? "" : "s") in \(space.displayName)")
  }

  /// Opens a tab of the Herdr space of `space` resuming `session`, labels its terminal with it and returns the terminal.
  private static func reopen(_ session: AgentSession, in space: Space, herdr: LiveHerdr) throws -> String? {
    let directory = SpaceResume.directory(of: session, in: space) { FileManager.default.fileExists(atPath: $0) }
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    let reply = try herdr.open(
      space, directory: directory, argv: SpaceResume.program(session, shell: shell), tabName: nil, window: nil)
    guard let terminal = SpaceRun.terminal(inReply: reply) else {
      return nil
    }
    do {
      try HcSocket.label(terminal, ["jm.session": session.key])
    } catch {
      printError("Could not label \(terminal) with \(session.key): \(error)")
    }
    return terminal
  }

  /// Shows `terminal`, which still runs `session`: focuses its pane, else, when Herdr shows it in none (e.g. its tab
  /// was closed under it), moves it into a new tab of the Herdr space of `space` (`SpaceAdopt`), which shows it.
  private static func show(running terminal: String, of session: AgentSession, in space: Space, herdr: LiveHerdr) {
    guard let window = try? herdr.layout(), window.pane(of: terminal) == nil else {
      focus(terminal: terminal, herdr: herdr)
      printError("\(session.shown) already runs: focused it")
      return
    }
    do {
      _ = try SpaceAdopt().adopt([terminal], into: space, name: "")
      printError(
        "\(session.shown) already runs in \(terminal), without a pane: moved it to a new tab of \(space.displayName)")
    } catch {
      printError("\(session.shown) already runs in \(terminal), without a pane, and could not move it: \(error)")
    }
  }

  private static func focus(terminal: String, herdr: LiveHerdr) {
    do {
      try herdr.focus(terminal: terminal)
    } catch {
      printError("Could not focus \(terminal): \(error)")
    }
  }
}
