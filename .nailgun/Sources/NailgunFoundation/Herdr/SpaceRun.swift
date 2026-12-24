import Foundation

/// What `space run` (`hrun`) runs and where: its arguments read as a pick or a run, the directories of a space offered,
/// and the program its terminal starts.
public enum SpaceRun {
  /// What `space open` opens: the space, the directory its terminal starts in, and its program (a shell when empty).
  public struct OpenTarget: Equatable, Sendable {
    public var space: Space
    public var directory: String
    public var argv: [String]
  }

  /// Resolves the positional arguments of `space open <space> [directory] [--] [argv...]` against `store`: finds the
  /// space, creating `catchall` when named and missing, defaulting the directory to `space.start`.
  public static func openTarget(_ positionals: [String], in store: SpaceStore) throws -> OpenTarget {
    guard let name = positionals.first else {
      throw SpaceStore.Failure(description: "space open needs a space")
    }
    let space: Space
    if let found = store.find(name) {
      space = found
    } else if name == SpaceName.catchall {
      space = try store.ensureCatchall()
    } else {
      throw SpaceStore.Failure(description: "No space \(name)")
    }
    let directory = positionals.dropFirst().first.map(Paths.expand) ?? space.start
    return OpenTarget(space: space, directory: directory, argv: Array(positionals.dropFirst(2)))
  }

  /// What the arguments of `space run` ask for.
  public enum Request: Equatable, Sendable {
    /// Pick a space, a directory of it and an agent or a shell; the query filters the spaces, empty for all.
    case pick(query: String)
    /// Run `command` (a shell when empty) in `directory`, the current one when nil.
    case run(directory: String?, command: [String])
  }

  /// The agents and shell `space run` offers when picking, the shell last.
  public static let tools = ["claude", "copilot", "opencode", "zsh"]
  /// The row of the space picker starting a space from a local repository, picked next.
  public static let newFromRepository = "Start a space from a repository"

  /// The space picker of `space run`: the spaces matching `query`, all without one, and first, without a query or
  /// when no space matches it, the row starting a space from a repository. `space` is nil for that row.
  public struct SpaceChoices: Equatable, Sendable {
    public var labels: [String]
    public var spaces: [Space?]
  }

  /// Returns the space picker of `spaces` for `query`, see `SpaceChoices`, each space shown as `label` gives it, e.g.
  /// with its status mark.
  public static func spaceChoices(
    _ spaces: [Space], query: String, label: (Space) -> String = { $0.directory }
  ) -> SpaceChoices {
    let matching = spaces.filter { query.isEmpty || FuzzyMatcher.matches($0.directory, query: query) }
    let offerNew = query.isEmpty || matching.isEmpty
    return SpaceChoices(
      labels: (offerNew ? [newFromRepository] : []) + matching.map(label),
      spaces: (offerNew ? [nil] : []) + matching.map { Optional($0) })
  }

  /// What to do with a directory in no space before running in it.
  public enum Homeless: Equatable, Sendable {
    /// Start a new space with its repository, the directory then taken in its worktree.
    case newSpace
    /// Add its repository to a space picked, the directory then taken in its worktree.
    case addToSpace
    /// Run in `catchall`, the directory as it is.
    case catchall

    /// The row offering it.
    public var label: String {
      switch self {
      case .newSpace: return "Start a new space with its repository"
      case .addToSpace: return "Add its repository to a space"
      case .catchall: return "Run in catchall"
      }
    }
  }

  /// Returns what to offer for a directory in no space: a new space or another one for its repository, when it is in
  /// one, then `catchall`.
  public static func homelessChoices(inRepository: Bool) -> [Homeless] {
    return (inRepository ? [.newSpace, .addToSpace] : []) + [.catchall]
  }

  /// Returns the name a space started from `repository` gets by default: the repository without its org, e.g. `infra`.
  public static func spaceName(for repository: LocalRepository) -> String {
    return String(repository.name.split(separator: "/").last ?? Substring(repository.name))
  }

  /// Returns the request of `arguments`: a pick without any or with a single word that is neither a path nor a
  /// command (`isCommand`, e.g. an alias the shell knows), else a run in the directory the first one names, when one, of
  /// the others. Throws on a path to a directory that does not exist.
  public static func request(
    _ arguments: [String], exists: (String) -> Bool, isDirectory: (String) -> Bool, isCommand: (String) -> Bool
  ) throws -> Request {
    guard let first = arguments.first else {
      return .pick(query: "")
    }
    if arguments.count == 1, !exists(first), !first.contains("/"), !isCommand(first) {
      return .pick(query: first)
    }
    if isDirectory(first) {
      return .run(directory: first, command: Array(arguments.dropFirst()))
    }
    if first.contains("/"), !exists(first) {
      throw SpaceStore.Failure(description: "No directory \(first)")
    }
    return .run(directory: nil, command: arguments)
  }

  /// A directory of a space to run in, as the picker shows it.
  public struct Directory: Equatable, Sendable {
    public var path: String
    public var label: String

    /// Returns a directory.
    public init(path: String, label: String) {
      self.path = path
      self.label = label
    }
  }

  /// Returns the directories of `space` to run in: its root, then each of its repositories.
  public static func directories(of space: Space) -> [Directory] {
    return [Directory(path: space.root, label: "\(space.displayName) (root)")]
      + space.config.repositories.map { Directory(path: space.path + "/" + $0.path, label: $0.path) }
  }

  /// Returns the index of the one directory whose label `query` matches, nil when none or several do.
  public static func preselected(_ directories: [Directory], query: String) -> Int? {
    guard !query.isEmpty else {
      return nil
    }
    let matching = directories.indices.filter { FuzzyMatcher.matches(directories[$0].label, query: query) }
    return matching.count == 1 ? matching[0] : nil
  }

  /// Returns the program of the terminal: an interactive zsh running `command`, so aliases work, then staying open,
  /// else an interactive `shell`. Both skip the dotfiles sync a new shell starts.
  public static func program(command: [String], shell: String) -> [String] {
    guard !command.isEmpty else {
      return ["env", "__HOME_SYNC_QUIET=1", shell, "-i"]
    }
    return ["env", "__HOME_SYNC_QUIET=1", "zsh", "-i", "-c", quoted(command) + "; exec zsh -i"]
  }

  /// The agents a space starts, the first by default.
  public static let agents = ["opencode", "claude", "copilot"]

  /// Returns the agent to start: `preferred` (`$AGENT`) when it is one of `agents`, else the first.
  public static func agent(preferred: String?) -> String {
    return preferred.flatMap { agents.contains($0) ? $0 : nil } ?? agents[0]
  }

  /// Returns the agent `space run` picks for `space` without asking: for `dotfiles`, `dotfilesPreferred`
  /// (`$DOTFILES_AGENT`) when it is one of `agents` else `opencode`; for any other space, `preferred` (`$AGENT`) when
  /// non-empty, else nil so the caller asks.
  public static func agent(for space: Space, preferred: String?, dotfilesPreferred: String? = nil) -> String? {
    if space.directory == SpaceName.dotfiles {
      return dotfilesPreferred.flatMap { agents.contains($0) ? $0 : nil } ?? "opencode"
    }
    return preferred.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Returns the program of a Herdr terminal starting the agent `tool` at the root of its space, as `msg` does (its
  /// repositories added, Claude trusting them), then zsh.
  public static func agentProgram(tool: String) -> [String] {
    return [
      "env", "__HOME_SYNC_QUIET=1", "AGENT=\(tool)", "zsh", "-i", "-c",
      #"__space_agent_start "$1" here; exec zsh -i"#, "zsh", tool,
    ]
  }

  /// Returns the terminal of a Herdr reply opening one, `{"space", "tab", "terminal"}`, nil when it has none.
  public static func terminal(inReply reply: String) -> String? {
    let decoded = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any]
    return decoded?["terminal"] as? String
  }

  /// Returns `words` as one shell command line, each word quoted when it needs to be.
  public static func quoted(_ words: [String]) -> String {
    let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
    return words.map { word in
      if !word.isEmpty, word.unicodeScalars.allSatisfy({ safe.contains($0) }) {
        return word
      }
      return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }.joined(separator: " ")
  }
}

extension HerdrWindow {
  /// Returns the pane showing `terminal`, nil when none does.
  public func pane(of terminal: String) -> String? {
    for space in spaces {
      for tab in space.tabs {
        if let shown = tab.terminals.first(where: { $0.terminal == terminal }) {
          return shown.pane
        }
      }
    }
    return nil
  }
}

extension HerdrWindow.HerdrSpace {
  /// Returns whether one of its tabs shows `terminal`.
  public func shows(_ terminal: String) -> Bool {
    return tabs.contains { $0.terminals.contains { $0.terminal == terminal } }
  }

  /// Returns the terminal of its tabs in `directory` or below, symlinks resolved, a shell before an agent, from each
  /// terminal's `directories` (its live one first, see `HcDetails.directories`); nil when none is.
  public func terminal(in directory: String, directories: [String: [String]]) -> String? {
    let resolve = { (path: String) in URL(fileURLWithPath: SpaceStore.normalize(path)).resolvingSymlinksInPath().path }
    let target = resolve(directory)
    let inside = tabs.flatMap(\.terminals).filter { terminal in
      guard let current = directories[terminal.terminal]?.first.map(resolve) else {
        return false
      }
      return current == target || current.hasPrefix(target + "/")
    }
    return (inside.first { $0.app == nil } ?? inside.first)?.terminal
  }
}

extension LiveHerdr {
  /// Opens a terminal in `directory` running `argv` (a shell when empty), in a new tab of the Herdr space of `space`
  /// (named `tabName` when given), else in a new Herdr space named after it, and labels it `jm.space=<space>` so
  /// jm-space keeps it there. Returns Herdr's reply, `{"space", "tab", "terminal"}`.
  public func open(_ space: Space, directory: String, argv: [String], tabName: String?, window: HerdrWindow?) throws
    -> String
  {
    let shown = (window ?? (try? layout()))?.space(of: space, labeled: [])
    var arguments: [String: Any] = ["folder": directory]
    if !argv.isEmpty {
      arguments["argv"] = argv
    }
    let command: String
    if let shown {
      command = "tab.new"
      arguments["space"] = shown.id
      if let tabName, !tabName.isEmpty {
        arguments["name"] = tabName
      }
    } else {
      command = "space.new"
      arguments["name"] = space.displayName
    }
    let reply = try HerdrSocket.run(command, arguments: arguments)
    if let decoded = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
      let terminal = decoded["terminal"] as? String
    {
      do {
        try HcSocket.label(terminal, ["jm.space": space.path])
      } catch {
        FileHandle.standardError.write(Data("Could not label \(terminal) with its space: \(error)\n".utf8))
      }
    }
    return String(decoding: reply, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Selects the Herdr space `id`.
  public func select(_ id: String) throws {
    try HerdrSocket.run("space.select", arguments: ["id": id])
  }

  /// Focuses the pane of `terminal`, selecting its Herdr space and tab.
  public func focus(terminal: String) throws {
    try HerdrSocket.run("pane.focus", arguments: ["terminal": terminal])
  }

  /// Returns each terminal's directories, its live one first (see `HcDetails.directories`).
  public func terminalDirectories() throws -> [String: [String]] {
    var directories: [String: [String]] = [:]
    for terminal in try HcSocket.terminals() {
      directories[terminal.address] = terminal.details.directories
    }
    return directories
  }

  /// Closes the Herdr space `id`, its terminals with it, without asking.
  public func close(_ id: String) throws {
    try HerdrSocket.run("space.close", arguments: ["id": id, "confirmed": true])
  }

  /// Splits a `shell` pane below the pane of `terminal`, then focuses that pane back.
  public func splitShellBelow(_ terminal: String, shell: String) throws {
    guard let pane = try layout().pane(of: terminal) else {
      throw SpaceStore.Failure(description: "No Herdr pane for the terminal \(terminal)")
    }
    try HerdrSocket.run("pane.split", arguments: ["direction": "down", "pane": pane, "argv": [shell]])
    try HerdrSocket.run("pane.focus", arguments: ["pane": pane])
  }
}
