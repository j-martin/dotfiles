import Foundation

/// What `space run` (`hrun`) runs and where: its arguments read as a pick or a run, the folders of a space offered,
/// and the program its terminal starts.
public enum SpaceRun {
  /// What the arguments of `space run` ask for.
  public enum Request: Equatable, Sendable {
    /// Pick a space, a folder of it and an agent or a shell; the query filters the spaces, empty for all.
    case pick(query: String)
    /// Run `command` (a shell when empty) in `folder`, the current one when nil.
    case run(folder: String?, command: [String])
  }

  /// The agents and shell `space run` offers when picking, the shell last.
  public static let tools = ["claude", "copilot", "zsh"]

  /// Returns the request of `arguments`: a pick without any or with a single word that is neither a path nor a
  /// command (`isCommand`, e.g. an alias the shell knows), else a run in the folder the first one names, when one, of
  /// the others. Throws on a path to a folder that does not exist.
  public static func request(
    _ arguments: [String], exists: (String) -> Bool, isFolder: (String) -> Bool, isCommand: (String) -> Bool
  ) throws -> Request {
    guard let first = arguments.first else {
      return .pick(query: "")
    }
    if arguments.count == 1, !exists(first), !first.contains("/"), !isCommand(first) {
      return .pick(query: first)
    }
    if isFolder(first) {
      return .run(folder: first, command: Array(arguments.dropFirst()))
    }
    if first.contains("/"), !exists(first) {
      throw SpaceStore.Failure(description: "No folder \(first)")
    }
    return .run(folder: nil, command: arguments)
  }

  /// A folder of a space to run in, as the picker shows it.
  public struct Folder: Equatable, Sendable {
    public var path: String
    public var label: String

    /// Returns a folder.
    public init(path: String, label: String) {
      self.path = path
      self.label = label
    }
  }

  /// Returns the folders of `space` to run in: its root, then each of its repos.
  public static func folders(of space: Space) -> [Folder] {
    return [Folder(path: space.root, label: "\(space.displayName) (root)")]
      + space.config.repos.map { Folder(path: space.path + "/" + $0.path, label: $0.path) }
  }

  /// Returns the index of the one folder whose label `query` matches, nil when none or several do.
  public static func preselected(_ folders: [Folder], query: String) -> Int? {
    guard !query.isEmpty else {
      return nil
    }
    let matching = folders.indices.filter { FuzzyMatcher.matches(folders[$0].label, query: query) }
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
}

extension LiveHerdr {
  /// Opens a terminal in `folder` running `argv` (a shell when empty), in a new tab of the Herdr space of `space`
  /// (named `tabName` when given), else in a new Herdr space named after it, and labels it `jm.space=<space>` so
  /// jm-tidy keeps it there. Returns Herdr's reply, `{"space", "tab", "terminal"}`.
  public func open(_ space: Space, folder: String, argv: [String], tabName: String?, window: HerdrWindow?) throws
    -> String
  {
    let shown = (window ?? (try? layout()))?.space(of: space, labeled: [])
    var arguments: [String: Any] = ["folder": folder]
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
    let reply = try Shell.run("herdr-app", ["do", command, Self.json(arguments)])
    if let decoded = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
      let terminal = decoded["terminal"] as? String
    {
      do {
        try Shell.run("hc", ["label", terminal, "jm.space=\(space.path)"])
      } catch {
        FileHandle.standardError.write(Data("Could not label \(terminal) with its space: \(error)\n".utf8))
      }
    }
    return String(decoding: reply, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Selects the Herdr space `id`.
  public func select(_ id: String) throws {
    try Shell.run("herdr-app", ["do", "space.select", Self.json(["id": id])])
  }

  /// Closes the Herdr space `id`, its terminals with it, without asking.
  public func close(_ id: String) throws {
    try Shell.run("herdr-app", ["do", "space.close", Self.json(["id": id, "confirmed": true])])
  }

  /// Splits a `shell` pane below the pane of `terminal`, then focuses that pane back.
  public func splitShellBelow(_ terminal: String, shell: String) throws {
    guard let pane = try layout().pane(of: terminal) else {
      throw SpaceStore.Failure(description: "No Herdr pane for the terminal \(terminal)")
    }
    try Shell.run("herdr-app", ["do", "pane.split", Self.json(["direction": "down", "pane": pane, "argv": [shell]])])
    try Shell.run("herdr-app", ["do", "pane.focus", Self.json(["pane": pane])])
  }

  private static func json(_ object: [String: Any]) throws -> String {
    return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
  }
}
