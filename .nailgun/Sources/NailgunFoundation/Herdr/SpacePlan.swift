import Foundation

/// The Herdr window as `herdr-app ls` prints it: spaces, their tabs and the terminals shown in them.
public struct HerdrWindow: Decodable, Equatable, Sendable {
  public struct Terminal: Decodable, Equatable, Sendable {
    public var terminal: String
    public var app: String?
    public var pane: String?

    public init(terminal: String, app: String? = nil, pane: String? = nil) {
      self.terminal = terminal
      self.app = app
      self.pane = pane
    }
  }

  public struct Tab: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var terminals: [Terminal]

    public init(id: String, name: String, terminals: [Terminal]) {
      self.id = id
      self.name = name
      self.terminals = terminals
    }
  }

  public struct HerdrSpace: Decodable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var directory: String?
    /// nil on this machine.
    public var machine: String?
    public var tabs: [Tab]

    public init(id: String, name: String, directory: String? = nil, machine: String? = nil, tabs: [Tab]) {
      self.id = id
      self.name = name
      self.directory = directory
      self.machine = machine
      self.tabs = tabs
    }

    enum CodingKeys: String, CodingKey {
      case id, name, machine, tabs
      case directory = "folder"
    }
  }

  public var spaces: [HerdrSpace]

  public init(spaces: [HerdrSpace]) {
    self.spaces = spaces
  }

  /// Returns the Herdr command naming what shows `terminal`, and its arguments: its tab (`tab.rename`) when no other
  /// agent shares it, shells not counting, the name Herdr's agent list shows; else its pane (`pane.rename`); nil when
  /// no tab of this machine shows it.
  public func titling(_ terminal: String, as title: String) -> (command: String, arguments: [String: String])? {
    for space in spaces where space.machine == nil {
      for tab in space.tabs {
        guard let shown = tab.terminals.first(where: { $0.terminal == terminal }) else {
          continue
        }
        if !tab.terminals.contains(where: { $0.terminal != terminal && $0.app != nil }) {
          return ("tab.rename", ["id": tab.id, "name": title])
        }
        return shown.pane.map { ("pane.rename", ["pane": $0, "name": title]) }
      }
    }
    return nil
  }

  /// Returns the terminals of the tab of this machine showing `terminal`, it included; just `terminal` when no tab
  /// shows it.
  public func tabTerminals(of terminal: String) -> [String] {
    for space in spaces where space.machine == nil {
      for tab in space.tabs where tab.terminals.contains(where: { $0.terminal == terminal }) {
        return tab.terminals.map(\.terminal)
      }
    }
    return [terminal]
  }

  /// Returns the terminals of the space of this machine showing `terminal`, tab by tab, it included; just `terminal`
  /// when no space shows it.
  public func spaceTerminals(of terminal: String) -> [String] {
    for space in spaces where space.machine == nil {
      let all = space.tabs.flatMap { $0.terminals.map(\.terminal) }
      if all.contains(terminal) {
        return all
      }
    }
    return [terminal]
  }

  /// Returns `terminal` when a tab of this machine shows it, else its nearest ancestor one shows (a sub-agent has no
  /// pane: its parent's tab stands for it), `parents` giving each terminal's parent; nil when none is shown.
  public func shownTerminal(of terminal: String, parents: [String: String]) -> String? {
    let shown = Set(spaces.filter { $0.machine == nil }.flatMap { $0.tabs.flatMap { $0.terminals.map(\.terminal) } })
    var current: String? = terminal
    var seen: Set<String> = []
    while let address = current, seen.insert(address).inserted {
      if shown.contains(address) {
        return address
      }
      current = parents[address]
    }
    return nil
  }

  /// Returns the dated space of the Herdr terminal `terminal` among `spaces`: the one its `jm.space` label (`label`)
  /// names, else the one whose Herdr space holds it (see `space(of:labeled:)`), nil when neither or undated (e.g.
  /// `catchall`, whose terminals are anywhere).
  public func space(ofTerminal terminal: String, label: String?, among all: [Space]) -> Space? {
    let spaces = all.filter { $0.kind != .undated }
    if let label, let labeled = spaces.first(where: { $0.path == label }) {
      return labeled
    }
    guard
      let holding = self.spaces.first(where: { herdr in
        herdr.machine == nil && herdr.tabs.contains { $0.terminals.contains { $0.terminal == terminal } }
      })
    else {
      return nil
    }
    return spaces.first { space(of: $0, labeled: []).map(\.id) == holding.id }
  }

  /// Returns the Herdr space of this machine standing for `space`: the one holding a terminal of `labeled` (labeled
  /// `jm.space=<space>`), else the one made in its directory or a directory under it, else the one named after it.
  public func space(of space: Space, labeled: Set<String>) -> HerdrSpace? {
    let mine = spaces.filter { $0.machine == nil }
    return mine.first { $0.tabs.contains { $0.terminals.contains { labeled.contains($0.terminal) } } }
      ?? mine.first { $0.directory == space.path || $0.directory?.hasPrefix(space.path + "/") == true }
      ?? mine.first { $0.name == space.displayName }
  }
}

/// What the plan knows of the terminals besides the layout.
public struct HerdrTerminalFacts: Equatable, Sendable {
  /// Each terminal's directory now.
  public var cwds: [String: String]
  /// Each labeled terminal's `jm.space` path.
  public var labels: [String: String]
  /// Each terminal's live directory, its foreground process's (e.g. its shell's after a `cd`), when known.
  public var liveCwds: [String: String]
  /// Each terminal's program, e.g. `claude` or `zsh`, when known.
  public var programs: [String: String]
  /// Each terminal labeled with an archived space: that space's path before it was archived.
  public var archivedLabels: [String: String] = [:]
  /// Each stray terminal kept in its labeled space (its `jm.stray.kept` label, that space's path), never asked about
  /// again while labeled with it.
  public var keptStrays: [String: String] = [:]

  /// Returns the directory telling whether the terminal strayed from its labeled space: a shell's live directory, where its
  /// `cd`s took it; another program's start directory, an agent's live directory following its tools' commands.
  public func strayDirectory(of terminal: String) -> String? {
    let program = programs[terminal].map { $0.hasPrefix("-") ? String($0.dropFirst()) : $0 }
    if let program, !SpacePlan.shells.contains(program) {
      return cwds[terminal] ?? liveCwds[terminal]
    }
    return liveCwds[terminal] ?? cwds[terminal]
  }
  /// The top-level entries of the home directory its own repository tracks (`.config`, `bin`, ...); nil when unknown, every
  /// entry then counting.
  public var homeEntries: Set<String>?

  public init(
    cwds: [String: String] = [:], labels: [String: String] = [:], liveCwds: [String: String] = [:],
    programs: [String: String] = [:], homeEntries: Set<String>? = nil
  ) {
    self.cwds = cwds
    self.labels = labels
    self.liveCwds = liveCwds
    self.programs = programs
    self.homeEntries = homeEntries
  }
}

/// `space plan`: the moves that put every terminal of this machine's Herdr spaces in its space. A terminal's
/// `jm.space` label wins, except `catchall`'s, which only says no space held it; another one goes where its directory is
/// (`space which`, a `root: ~` space not counting), else to the `root: ~` space (dotfiles) when its directory is the home
/// directory or under an entry the home directory's own repository tracks (a catchall terminal in the home directory itself,
/// where its tabs start, staying in catchall), else to `catchall`, and is left alone when several
/// spaces hold it (ambiguous). A labeled terminal whose live directory another space holds, or none, is a stray: its label
/// still wins, `space arrange` asking what to do with it.
public struct SpacePlan: Encodable, Equatable, Sendable {
  /// A Herdr space and tab terminals leave.
  public struct Source: Encodable, Equatable, Sendable {
    public var space: String
    public var tab: String
    public var tabName: String
  }

  /// The space terminals go to, and its Herdr space when one is open.
  public struct Target: Encodable, Equatable, Sendable {
    public var path: String
    public var name: String
    public var herdrSpace: String?
  }

  /// Terminals of one tab going to one space: the whole tab when none of it stays.
  public struct Move: Encodable, Equatable, Sendable {
    public var from: Source
    public var terminals: [String]
    public var whole: Bool
    public var to: Target
  }

  /// A terminal several spaces hold, left where it is.
  public struct Ambiguous: Encodable, Equatable, Sendable {
    public var terminal: String
    public var from: Source
    public var candidates: [String]
  }

  /// A terminal whose `jm.space` label names one space while its live directory is in another space's directory (`holder`),
  /// or in none (nil); the plan still takes it to its labeled space.
  public struct Stray: Encodable, Equatable, Sendable {
    public var terminal: String
    public var program: String?
    public var from: Source
    public var cwd: String
    public var label: Target
    public var holder: Target?
    /// The directory it started in, nil when unknown.
    public var startDirectory: String? = nil
    /// Whether its labeled space is archived.
    public var labelArchived = false

    /// Whether it runs only its shell, which can go back to its start directory.
    public var idleShell: Bool {
      return program.map { SpacePlan.shells.contains($0.hasPrefix("-") ? String($0.dropFirst()) : $0) } ?? false
    }
  }

  /// The label of a stray terminal kept in its labeled space, that space's path: never asked about again while labeled
  /// with it.
  public static let keptLabel = "jm.stray.kept"

  /// The shells a terminal runs when idle.
  static let shells: Set<String> = ["zsh", "bash", "fish", "sh"]

  /// `catchall` terminals sharing a repository, worth a space of their own (`msc`, then moving them there).
  public struct Suggestion: Encodable, Equatable, Sendable {
    public var repository: String
    public var terminals: [String]
  }

  public var moves: [Move]
  public var ambiguous: [Ambiguous]
  public var suggestions: [Suggestion]
  public var strays: [Stray] = []
  /// The Herdr spaces of this machine standing for no space, or for one another Herdr space already stands for: what
  /// their terminals' moves leave there stays unmanaged.
  public var unmanaged: [String] = []

  /// Returns the plan for `layout`, its terminals' `facts` and the spaces of `store`.
  public static func make(layout: HerdrWindow, facts: HerdrTerminalFacts, store: SpaceStore) -> SpacePlan {
    let spaces = store.list()
    let catchall = store.root + "/" + SpaceName.catchall
    func name(of path: String) -> String {
      return spaces.first { $0.path == path }?.displayName ?? SpaceName.undated((path as NSString).lastPathComponent)
    }
    let home = SpaceStore.normalize(Paths.expand("~"))
    let homeSpaces = spaces.filter { SpaceStore.normalize($0.root) == home }
    /// The `root: ~` space (dotfiles) for a directory of the home directory's own repository, not of a repository under it nor of an
    /// entry it does not track (e.g. `~/src`).
    func homeSpace(of cwd: String) -> String? {
      let directory = SpaceStore.normalize(cwd)
      guard homeSpaces.count == 1, directory == home || directory.hasPrefix(home + "/") else {
        return nil
      }
      if directory != home, let entries = facts.homeEntries,
        !entries.contains(String(directory.dropFirst(home.count + 1).split(separator: "/").first ?? ""))
      {
        return nil
      }
      let repository = GitRepository.root(of: directory, exists: { FileManager.default.fileExists(atPath: $0) })
      return repository == nil || repository == home ? homeSpaces[0].path : nil
    }
    let local = layout.spaces.filter { $0.machine == nil }
    func path(ofHerdr space: HerdrWindow.HerdrSpace) -> String? {
      if let directory = space.directory.map(SpaceStore.normalize) {
        if directory == catchall || spaces.contains(where: { $0.path == directory }) {
          return directory
        }
      }
      return spaces.first { $0.displayName == space.name }?.path ?? (space.name == SpaceName.catchall ? catchall : nil)
    }
    var herdrOf: [String: String] = [:]
    for space in local {
      if let path = path(ofHerdr: space), herdrOf[path] == nil {
        herdrOf[path] = space.id
      }
    }
    var plan = SpacePlan(moves: [], ambiguous: [], suggestions: [])
    plan.unmanaged = local.filter { space in path(ofHerdr: space).map { herdrOf[$0] != space.id } ?? true }.map(\.id)
    var inCatchall: [(terminal: String, cwd: String)] = []
    for space in local {
      let current = path(ofHerdr: space).flatMap { herdrOf[$0] == space.id ? $0 : nil }
      for tab in space.tabs {
        let source = Source(space: space.id, tab: tab.id, tabName: tab.name)
        var groups: [String: [String]] = [:]
        var order: [String] = []
        for terminal in tab.terminals.map(\.terminal) {
          let target: String
          if let label = facts.labels[terminal], label != catchall, spaces.contains(where: { $0.path == label }) {
            target = label
            if let cwd = facts.strayDirectory(of: terminal), facts.keptStrays[terminal] != label {
              let matches = store.which(cwd, homeRoot: false, among: spaces).map(\.space.path)
              let holder = matches.count == 1 ? matches.first : matches.isEmpty ? homeSpace(of: cwd) : nil
              if !matches.contains(label), holder != label {
                plan.strays.append(
                  Stray(
                    terminal: terminal, program: facts.programs[terminal], from: source, cwd: cwd,
                    label: Target(path: label, name: name(of: label), herdrSpace: herdrOf[label]),
                    holder: holder.map { Target(path: $0, name: name(of: $0), herdrSpace: herdrOf[$0]) },
                    startDirectory: facts.cwds[terminal]))
              }
            }
          } else if let label = facts.archivedLabels[terminal], let cwd = facts.strayDirectory(of: terminal) {
            let matches = store.which(cwd, homeRoot: false, among: spaces).map(\.space.path)
            let holder = matches.count == 1 ? matches.first : matches.isEmpty ? homeSpace(of: cwd) : nil
            plan.strays.append(
              Stray(
                terminal: terminal, program: facts.programs[terminal], from: source, cwd: cwd,
                label: Target(path: label, name: name(of: label), herdrSpace: nil),
                holder: holder.map { Target(path: $0, name: name(of: $0), herdrSpace: herdrOf[$0]) },
                startDirectory: facts.cwds[terminal], labelArchived: true))
            continue
          } else if let cwd = facts.strayDirectory(of: terminal),
            facts.labels[terminal] == catchall, SpaceStore.normalize(cwd) == home
          {
            // Where a catchall tab starts (`Space.start`): the home directory itself stays its, not the dotfiles'.
            target = catchall
          } else if let cwd = facts.strayDirectory(of: terminal) {
            let matches = store.which(cwd, homeRoot: false, among: spaces).map(\.space.path)
            if matches.count > 1 {
              if current.map(matches.contains) != true {
                plan.ambiguous.append(Ambiguous(terminal: terminal, from: source, candidates: matches))
              }
              continue
            }
            target = matches.first ?? homeSpace(of: cwd) ?? catchall
          } else {
            continue
          }
          if target == catchall, let cwd = facts.strayDirectory(of: terminal) {
            inCatchall.append((terminal, cwd))
          }
          if target == current {
            continue
          }
          if groups[target] == nil {
            order.append(target)
          }
          groups[target, default: []].append(terminal)
        }
        for target in order {
          let terminals = groups[target] ?? []
          plan.moves.append(
            Move(
              from: source, terminals: terminals, whole: terminals.count == tab.terminals.count,
              to: Target(path: target, name: name(of: target), herdrSpace: herdrOf[target])))
        }
      }
    }
    var byRepository: [String: [String]] = [:]
    var repositoryOrder: [String] = []
    for (terminal, cwd) in inCatchall {
      guard let repository = GitRepository.root(of: cwd, exists: { FileManager.default.fileExists(atPath: $0) }),
        repository != home
      else {
        continue
      }
      if byRepository[repository] == nil {
        repositoryOrder.append(repository)
      }
      byRepository[repository, default: []].append(terminal)
    }
    plan.suggestions = repositoryOrder.compactMap { repository in
      let terminals = byRepository[repository] ?? []
      return terminals.count > 1 ? Suggestion(repository: repository, terminals: terminals) : nil
    }
    return plan
  }
}

/// Reads the Herdr window and its terminals through the Herdr app's and Herdr core's sockets.
public struct LiveHerdr {
  public init() {}

  /// Returns the layout of the Herdr window.
  public func layout() throws -> HerdrWindow {
    return try JSONDecoder().decode(HerdrWindow.self, from: HerdrSocket.layout())
  }

  /// Returns the terminals' directories, the `jm.space` label of those carrying one of the `spaces`' paths, or one of the
  /// `archived` spaces' paths before they were archived, and the top-level entries the home directory's own repository tracks.
  public func facts(spaces: [String], archived: Set<String> = []) throws -> HerdrTerminalFacts {
    let wanted = Set(spaces)
    var facts = HerdrTerminalFacts(homeEntries: homeEntries())
    for terminal in try HcSocket.terminals() {
      facts.cwds[terminal.address] = terminal.details.cwd
      facts.liveCwds[terminal.address] = terminal.details.liveCwd
      facts.programs[terminal.address] = terminal.terminal.agent
      if let label = terminal.details.labels?["jm.space"], wanted.contains(label) {
        facts.labels[terminal.address] = label
      } else if let label = terminal.details.labels?["jm.space"], archived.contains(label) {
        facts.archivedLabels[terminal.address] = label
      }
      if let kept = terminal.details.labels?[SpacePlan.keptLabel], !kept.isEmpty {
        facts.keptStrays[terminal.address] = kept
      }
    }
    return facts
  }

  /// The top-level entries the home directory's own repository tracks, nil when it is no repository or git cannot list them.
  private func homeEntries() -> Set<String>? {
    let home = SpaceStore.normalize(Paths.expand("~"))
    guard GitRepository.root(of: home, exists: { FileManager.default.fileExists(atPath: $0) }) == home,
      let listing = try? Shell.run("git", ["-C", home, "ls-tree", "--name-only", "HEAD"])
    else {
      return nil
    }
    return Set(String(decoding: listing, as: UTF8.self).split(separator: "\n").map(String.init))
  }
}
