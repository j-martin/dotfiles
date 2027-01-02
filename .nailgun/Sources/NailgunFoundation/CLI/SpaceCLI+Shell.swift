import Foundation

/// `space show`, `space close`, `space label`, `space holding`, `space ticket` and `space git`: what the shell
/// wrappers (`msc`, `msr`, `msg`, `gnc`, `gw`, `git`...) need of a space and its Herdr space, so they only `cd`.
extension SpaceCLI {
  /// Runs `space show [space] [directory] [--focus]`: selects the Herdr space of the space (the current one, else the one
  /// picked, without one), else opens one named after it
  /// with a shell in the directory, its `start` by default (a review space's PR worktree), when the Herdr app is
  /// installed. A main checkout one of its repositories links is taken through the link. With `--focus`, a shown Herdr space
  /// gets its terminal in the directory focused, a shell before an agent, else a new tab with a shell there. A Herdr space
  /// opened anew offers to resume the sessions open when the space was last used (`space resume --last`). Prints the
  /// directory first, for the shell to `cd` to even when Herdr fails.
  static func show(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    let directory =
      arguments.positionals.dropFirst().first.map { inside(space, Paths.expand($0), store: store) }
      ?? space.start
    print(directory)
    if try showInHerdr(space, directory: directory, focus: arguments.flag("focus")) {
      offerResume(space, settings: settings, prompter: prompter)
    }
    return 0
  }

  /// Selects the Herdr space of `space`, else opens one with a shell in `directory`, when the Herdr app is installed; with
  /// `focus`, a shown one gets its terminal in `directory` focused, else a new tab with a shell there. Returns whether it
  /// opened a Herdr space.
  @discardableResult
  static func showInHerdr(_ space: Space, directory: String, focus: Bool) throws -> Bool {
    guard HerdrSocket.isAvailable else {
      return false
    }
    let herdr = LiveHerdr()
    let window = try herdr.layout()
    if let shown = window.space(of: space, labeled: []) {
      if !focus {
        try herdr.select(shown.id)
      } else if let terminal = shown.terminal(in: directory, directories: try herdr.terminalDirectories()) {
        try herdr.focus(terminal: terminal)
      } else {
        try herdr.select(shown.id)
        _ = try herdr.open(space, directory: directory, argv: [], tabName: nil, window: window)
      }
    } else {
      printError("Opening the Herdr space \(space.displayName)")
      _ = try herdr.open(space, directory: directory, argv: [], tabName: nil, window: window)
      return true
    }
    return false
  }

  /// Returns `directory` through the space directory (see `SpaceStore.which`), e.g. a main checkout through the link of
  /// the space to it, when that path exists; else `directory`.
  private static func inside(_ space: Space, _ directory: String, store: SpaceStore) -> String {
    guard let path = store.which(directory, homeRoot: false, among: [space]).first?.path,
      FileManager.default.fileExists(atPath: path)
    else {
      return directory
    }
    return path
  }

  /// Runs `space close [space]`: closes the Herdr space of the space (the current one, else the one picked, without
  /// one), when the Herdr app is installed. The space may be a path already removed, e.g. by `space rm`.
  static func close(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard HerdrSocket.isAvailable else {
      return 0
    }
    let store = SpaceStore(root: settings.root)
    guard let name = arguments.positionals.first else {
      try closeHerdrSpace(of: try currentSpace(arguments, settings: settings, prompter: prompter))
      return 0
    }
    try closeHerdrSpace(of: store.find(name) ?? store.load(Paths.expand(name)))
    return 0
  }

  /// Closes the Herdr space of `space`, when it has one.
  private static func closeHerdrSpace(of space: Space) throws {
    let herdr = LiveHerdr()
    if let shown = try herdr.layout().space(of: space, labeled: []) {
      try herdr.close(shown.id)
    }
  }

  /// Runs `space label [directory] [--terminal <address>]... [--clear]`: labels this Herdr terminal (`$HC_TERMINAL_ID`),
  /// or each `--terminal`, `jm.space=<space>` with the one space holding the directory, the current one by default, so
  /// jm-space keeps it there; `--clear` removes the label. Does nothing outside Herdr or when no single space holds it.
  static func label(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    let terminals =
      arguments.values("terminal").isEmpty
      ? [ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? ""].filter { !$0.isEmpty }
      : arguments.values("terminal")
    guard !terminals.isEmpty, HcSocket.isAvailable else {
      return 0
    }
    let path: String
    if arguments.flag("clear") {
      path = ""
    } else if let space = SpaceStore(root: settings.root).holding(directory(arguments)) {
      path = space.path
    } else {
      return 0
    }
    var failed = false
    for terminal in terminals {
      do {
        try HcSocket.label(terminal, ["jm.space": path])
      } catch {
        printError("Could not label \(terminal) with its space: \(error)")
        failed = true
      }
    }
    return failed && !arguments.values("terminal").isEmpty ? 1 : 0
  }

  /// Runs `space title <title> [--terminal <address>]`: names what Herdr shows this terminal (`$HC_TERMINAL_ID`), or
  /// `--terminal`, in: its tab, else its pane when the tab holds several, see `HerdrWindow.titling`. How an agent
  /// names itself, e.g. `PLT-1 - infra/12 - Fix the login`.
  static func title(_ arguments: Arguments) throws -> Int32 {
    let title = arguments.positionals.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    guard !title.isEmpty else {
      throw SpaceStore.Failure(description: "No title given: space title <title>")
    }
    guard
      let terminal = arguments.value("terminal") ?? ProcessInfo.processInfo.environment["HC_TERMINAL_ID"],
      !terminal.isEmpty, HerdrSocket.isAvailable
    else {
      throw SpaceStore.Failure(description: "Not in a Herdr terminal: give --terminal <address>")
    }
    guard let titling = try LiveHerdr().layout().titling(terminal, as: title) else {
      throw SpaceStore.Failure(description: "Herdr shows no tab of \(terminal)")
    }
    try HerdrSocket.run(titling.command, arguments: titling.arguments)
    printError("Named \(terminal)'s \(titling.command == "tab.rename" ? "tab" : "pane") \(title)")
    return 0
  }

  /// Runs `space notes set [--scope pane|tab|space] <text...> [--terminal <address>]`: sets the note of the tab
  /// (default), pane, or space of this terminal (`$HC_TERMINAL_ID`) or `--terminal`.
  static func noteSet(_ arguments: Arguments) throws -> Int32 {
    let text = arguments.positionals.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      throw SpaceStore.Failure(description: "Give the note's text: space notes set <text>")
    }
    return try applyNote(arguments, text: text, delete: false)
  }

  /// Runs `space notes delete [--scope pane|tab|space] [--terminal <address>] [--all]`: deletes the note of this
  /// terminal's tab/pane/space, or with `--all` picks among every note across Herdr terminals.
  static func noteDelete(_ arguments: Arguments, prompter: Prompter) throws -> Int32 {
    if arguments.flag("all") {
      return try pickNotes(prompter: prompter)
    }
    return try applyNote(arguments, text: "", delete: true)
  }

  private static func applyNote(_ arguments: Arguments, text: String, delete: Bool) throws -> Int32 {
    guard
      let given = arguments.value("terminal") ?? ProcessInfo.processInfo.environment["HC_TERMINAL_ID"],
      !given.isEmpty, HcSocket.isAvailable
    else {
      throw SpaceStore.Failure(description: "Not in a Herdr terminal: give --terminal <address>")
    }
    let named = arguments.value("scope") ?? NoteScope.tab.rawValue
    guard let scope = NoteScope(rawValue: named) else {
      throw SpaceStore.Failure(description: "--scope is pane, tab or space, not \(named)")
    }
    let layout = HerdrSocket.isAvailable ? try LiveHerdr().layout() : nil
    var terminal = given
    if let layout {
      let parents = try HcSocket.terminals().reduce(into: [String: String]()) { $0[$1.address] = $1.parent }
      terminal = layout.shownTerminal(of: given, parents: parents) ?? given
    }
    let holders: [String]
    switch scope {
    case .pane: holders = [terminal]
    case .tab: holders = layout?.tabTerminals(of: terminal) ?? [terminal]
    case .space: holders = layout?.spaceTerminals(of: terminal) ?? [terminal]
    }
    // A sub-agent's note stays on its own terminal, outside the tab showing it: deleting clears that one too.
    let cleared = delete && !holders.contains(given) ? holders + [given] : holders
    for address in cleared where address != terminal || delete {
      try HcSocket.label(address, [scope.label: "", scope.timeLabel: ""])
    }
    if delete {
      printError("Deleted the note of \(terminal)'s \(scope.rawValue)")
      return 0
    }
    try HcSocket.label(terminal, [scope.label: text, scope.timeLabel: ISO8601DateFormatter().string(from: Date())])
    printError("Noted on \(terminal)'s \(scope.rawValue): \(text)")
    return 0
  }

  /// Runs `space note --pick`: lists every note of the Herdr terminals, none picked, and deletes the ones picked.
  static func pickNotes(prompter: Prompter) throws -> Int32 {
    guard HcSocket.isAvailable else {
      throw SpaceStore.Failure(description: "Herdr core is not running: no notes to pick")
    }
    let terminals = try HcSocket.terminals()
    let layout = HerdrSocket.isAvailable ? try LiveHerdr().layout() : nil
    let entries = HerdrNotes.entries(
      labels: terminals.reduce(into: [:]) { $0[$1.address] = $1.details.labels ?? [:] },
      parents: terminals.reduce(into: [:]) { $0[$1.address] = $1.parent }, layout: layout)
    guard !entries.isEmpty else {
      printError("No notes")
      return 0
    }
    let picked = try prompter.pick(
      "Notes to delete (space toggles one, enter deletes them)", items: entries.map(HerdrNotes.line),
      multiple: true, preselected: [])
    for index in picked {
      let entry = entries[index]
      try HcSocket.label(entry.terminal, [entry.label: "", entry.timeLabel: ""])
      printError("Deleted the \(entry.scope) note of \(entry.place)")
    }
    if picked.isEmpty {
      printError("No note deleted")
    }
    return 0
  }

  /// What a note of `space note` is on, and the terminal label holding it.
  enum NoteScope: String, CaseIterable {
    case pane, tab, space

    var label: String { "jm.note.\(rawValue)" }

    /// The label holding when the note was put, as an ISO 8601 date.
    var timeLabel: String { "\(label).at" }
  }

  /// Runs `space holding [directory]`: prints the directory and the name, tab separated, of the one space holding the
  /// directory, the current one by default, a `root: ~` space not counting; fails when none or several do.
  static func holding(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    guard let space = SpaceStore(root: settings.root).holding(directory(arguments)) else {
      return 1
    }
    print(space.path + "\t" + space.displayName)
    return 0
  }

  /// Runs `space ticket [directory]`: prints the ticket of the one space holding the directory, the current one by
  /// default; fails when none does or it has no ticket.
  static func ticket(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    guard let ticket = SpaceStore(root: settings.root).holding(directory(arguments))?.ticket else {
      return 1
    }
    print(ticket)
    return 0
  }

  /// Runs `space repository`: prints the directory of a repository of the one space holding the current directory: the one it is in,
  /// else the space's only one, else the one picked (what `hbp` and `hpc` run in at a space root).
  static func repository(settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let cwd = FileManager.default.currentDirectoryPath
    guard let space = SpaceStore(root: settings.root).holding(cwd) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(cwd)) is not in a space")
    }
    let each = SpaceGitEach(space: space)
    let targets = each.targets
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "The space \(space.displayName) has no repositories")
    }
    if let target = each.target(holding: cwd) ?? (targets.count == 1 ? targets[0] : nil) {
      print(target.path)
      return 0
    }
    print(targets[try prompter.pickOne("Repository of \(space.displayName)", items: targets.map(\.name))].path)
    return 0
  }

  /// Runs `space cd [space] [--all] [--[no-]switch]`: prints the directory picked in the space named, else the one space
  /// holding the current directory (else this Herdr terminal's), else (and with `--all`) the space picked, the ones
  /// holding the current directory first, then the latest; then its root or one of its repositories, then a directory or file under
  /// it (`SpaceCd.files`, a file opened with `nailgun open`, its content or entries under the list), the highlighted space's or repository's details (branch, PR,
  /// notes, see `SpaceCd`) under the list, the cached ones shown while fresh ones are computed. One picker, its tabs
  /// always Spaces, Repositories and Files (`SpaceCdSelection`), then Agents and Panes tabs (`SpaceCd.agentTabs`): the Herdr agents and closed sessions, then the other terminals
  /// (`SpaceCd.agents`), of every space, the space's, then the directory's, focused or resumed, printing nothing;
  /// then GitHub, Jira and Links tabs (`SpaceCd.linkTabs`): the PRs, tickets and context URLs of every space, then the
  /// space's, opened in the browser, the PRs' and tickets' details fetched once shown, a PR merged with ⌃E (once confirmed), a ticket transitioned with ⌃T. In the space it started in, only its repositories are offered; a pasted PR URL or ticket also finds the repositories of every space, in the space and repository pickers (`SpaceCd.repositoryRows`). `--switch`, the default in a Herdr terminal (`SpaceCd.switches`), shows the directory in Herdr instead of printing it, except a directory of the space of the terminal whose shell runs it, still printed for it to `cd` to.
  static func cd(_ arguments: Arguments, settings: SpacesSettings, prompter base: Prompter) throws -> Int32 {
    let prompter: Prompter = base is TerminalPrompter ? PickerConfirming(base) : base
    let store = SpaceStore(root: settings.root)
    let cache = SpaceCdCache()
    if arguments.flag("switch") {
      try requireHerdr("space cd --switch")
    }
    let switching = SpaceCd.switches(
      flag: arguments.flag("switch"), noSwitch: arguments.flag("no-switch"),
      terminal: ProcessInfo.processInfo.environment["HC_TERMINAL_ID"], herdrRunning: HerdrSocket.isAvailable)
    let herdr = liveHerdr()
    let running = herdr == nil ? [:] : SpaceResume.running(SpaceSessions.liveTerminals() ?? [])
    let agents = { (spaces: [Space], directory: String?) -> [SpaceCd.Agent] in
      herdr == nil ? [] : SpaceCd.agents(of: spaces, herdr: herdr, running: running, directory: directory)
    }
    let trackers = Trackers.live(defaultName: settings.defaultTracker)
    let links = { (spaces: [Space]) in
      SpaceCd.links(of: spaces) { task in try? trackers.tracker(task.tracker).url(of: task.key) }
    }
    let context = CdContext(
      cache: cache, settings: settings, prompter: prompter, switching: switching,
      fromShell: arguments.value("terminal") == nil)
    var inside: Space?
    var selection = SpaceCdSelection()
    /// The row to highlight once back in the picker after an action, e.g. the one above a row removed.
    var landing: (tab: Int, item: Int)?
    if let name = arguments.positionals.first {
      guard let resolved = SpaceCd.resolve(name, in: store) else {
        throw SpaceStore.Failure(description: "No space \(name) in \(settings.root)")
      }
      selection = .picked(
        resolved.space, offered: SpaceCd.offered(in: resolved.space, withRoot: true), directory: resolved.choice)
    } else if let terminal = arguments.value("terminal"), let space = SpaceCLI.terminalSpace(store, terminal: terminal)
    {
      inside = space
      selection = .picked(space, offered: SpaceCd.offered(in: space, withRoot: false))
    } else if arguments.value("terminal") == nil, let current = currentSpace(store, all: arguments.flag("all")) {
      inside = current
      selection = .picked(current, offered: SpaceCd.offered(in: current, withRoot: false))
    }
    while true {
      let holding = store.which(FileManager.default.currentDirectoryPath, homeRoot: false).map(\.space)
      let unheld = store.list().sorted { $0.directory > $1.directory }.filter { !holding.map(\.path).contains($0.path) }
      let others = SpaceCd.latestFirst(unheld.map(SpaceStatus.lastActivity(of:))).map { unheld[$0] }
      let spaces = holding + others
      guard !spaces.isEmpty else {
        throw SpaceStore.Failure(description: "No space in \(settings.root): create one with `space create`")
      }
      let listed = store.list(archived: true)
      let archived = SpaceCd.latestFirst(listed.map(SpaceMaintenance.archivedAt)).map { listed[$0] }
      let spacesTab = spacesPickerTab(spaces, archived: archived, context: context)
      let space = selection.space
      let offered =
        space.map { latestFirst(SpaceCd.offered(in: $0, withRoot: false), in: $0).filter { $0 != 0 } } ?? []
      let elsewhere = space.map { SpaceCd.repositoryRows(of: store.list(), excluding: $0.path) } ?? []
      let repositoriesTab = space.map {
        repositoriesPickerTab(of: $0, offered: offered, elsewhere: elsewhere, context: context)
      }
      let choices = space.map(SpaceCd.choices) ?? []
      let base = selection.directory.map { choices[$0].path }
      let modified =
        space.flatMap { space in
          selection.directory.map {
            SpaceCd.byModification(
              SpaceCd.files(from: choices[$0], rootChoice: $0 == 0, of: space, switching: switching))
          }
        } ?? []
      let files = modified.map(\.go)
      let scopeAgents = agents(space.map { [$0] } ?? spaces, selection.directory == 0 ? nil : base)
      if selection.tab == SpaceCdSelection.filesTab, let space, files.count == 1, scopeAgents.isEmpty {
        try go(to: files[0], in: space, context: context)
        return 0
      }
      let filesTab = PickerTab(
        title: "Files",
        items: space.map { space in
          modified.enumerated().map { index, file in
            let label = SpaceCd.label(file.go, in: space, base: base ?? "")
            return index == 0 ? label : SpaceCd.aged(label, file.modified)
          }
        } ?? [],
        details: SpaceCd.fileDetails(files))
      let title =
        base.map { "Go to \(Paths.abbreviate($0))" } ?? space.map { "Directory of \($0.displayName)" } ?? "Space"
      let picked = try pick(
        title,
        tabs: [
          spacesTab.tab, repositoriesTab ?? PickerTab(title: "Worktrees", items: []), filesTab,
        ],
        selected: landing?.tab ?? selection.tab, highlighted: landing, agents: scopeAgents,
        links: links(space.map { [$0] } ?? spaces), withSpace: space == nil, context: context, scope: space)
      landing = nil
      let archivedRows = spacesTab.spaces.count..<(spacesTab.spaces.count + archived.count)
      switch picked {
      case .item(let tab, let index, _, SpaceCd.copyKey.key?):
        landing = (tab, max(index, 0))
        switch tab {
        case SpaceCdSelection.spacesTab where spacesTab.spaces.indices.contains(index):
          copy(spacesTab.spaces[index].path)
        case SpaceCdSelection.spacesTab where archivedRows.contains(index):
          copy(archived[index - archivedRows.lowerBound].path)
        case SpaceCdSelection.spacesTab where index >= archivedRows.upperBound:
          let row = spacesTab.repositories[index - archivedRows.upperBound]
          copy(SpaceCd.choices(in: row.space)[row.choice].path)
        case SpaceCdSelection.repositoriesTab where index >= offered.count:
          let row = elsewhere[index - offered.count]
          copy(SpaceCd.choices(in: row.space)[row.choice].path)
        case SpaceCdSelection.repositoriesTab:
          copy(space.flatMap { offered.indices.contains(index) ? SpaceCd.choices(in: $0)[offered[index]].path : nil })
        default:
          copy(files.indices.contains(index) ? SpaceCd.path(of: files[index]) : nil)
        }
      case .item(SpaceCdSelection.spacesTab, _, let query, SpaceCd.newKey("").key?):
        return try createFromCd(named: query, context: context)
      case .item(SpaceCdSelection.spacesTab, let index, _, "d") where index >= 0 && index < spacesTab.spaces.count:
        let removed = spacesTab.spaces[index]
        landing = (SpaceCdSelection.spacesTab, index)
        guard try prompter.confirm("Archive the space \(removed.displayName)?", default: false) else {
          continue
        }
        _ = try remove(try Arguments([removed.path], valued: []), settings: settings, prompter: prompter)
        landing = (SpaceCdSelection.spacesTab, max(index - 1, 0))
        if selection.space?.path == removed.path {
          selection = SpaceCdSelection()
        }
      case .item(SpaceCdSelection.spacesTab, let index, _, "d") where archivedRows.contains(index):
        landing = (SpaceCdSelection.spacesTab, index)
        if try deleteArchived(archived[index - archivedRows.lowerBound], settings: settings, prompter: prompter) {
          landing = (SpaceCdSelection.spacesTab, max(index - 1, 0))
        }
      case .item(SpaceCdSelection.repositoriesTab, let index, _, let key?) where key == "n" || key == "d":
        guard let space else {
          throw SpaceStore.Failure(description: "Pick a space first, to add a repository to it")
        }
        let choice = offered.indices.contains(index) ? offered[index] : 0
        let worktree = choice > 0 ? space.config.repositories[choice - 1] : nil
        landing = (SpaceCdSelection.repositoriesTab, max(index, 0))
        let changed: Space
        if key == "d" {
          guard let worktree, let removed = try removeWorktree(worktree, in: space, context: context) else {
            continue
          }
          landing = (SpaceCdSelection.repositoriesTab, max(index - 1, 0))
          changed = removed
        } else if let worktree {
          changed = try newWorktree(from: worktree, in: space, context: context)
        } else {
          changed = try addRepositories(to: space, context: context)
        }
        selection = .picked(changed, offered: SpaceCd.offered(in: changed, withRoot: changed.path != inside?.path))
        selection.tab = SpaceCdSelection.repositoriesTab
      case .newAgent(let target):
        guard let target else {
          throw SpaceStore.Failure(description: "Pick a space first, to start an agent in it")
        }
        let directory = target.path == space?.path ? base : nil
        try startAgent(in: target, directory: directory ?? target.root)
        return 0
      case .suspend(let agent, let tab, let item):
        try suspend(agent, context: context)
        landing = (tab, item)
      case .root(let tab, let item):
        let highlighted =
          tab == SpaceCdSelection.spacesTab && spacesTab.spaces.indices.contains(item) ? spacesTab.spaces[item] : nil
        guard let target = space ?? highlighted else {
          throw SpaceStore.Failure(description: "Pick a space first, to open its root")
        }
        let goes = SpaceCd.files(
          from: SpaceCd.choices(in: target)[0], rootChoice: true, of: target, switching: switching)
        if let first = SpaceCd.byModification(goes).first {
          try go(to: first.go, in: target, context: context)
        }
        return 0
      case .item(SpaceCdSelection.spacesTab, let index, _, _) where archivedRows.contains(index):
        let picked = archived[index - archivedRows.lowerBound]
        landing = (SpaceCdSelection.spacesTab, index)
        if let restored = try restore(picked, settings: settings, prompter: prompter) {
          landing = nil
          guard !switching else {
            if try showInHerdr(restored, directory: restored.start, focus: false) {
              offerResume(restored, settings: settings, prompter: prompter)
            }
            return 0
          }
          selection = .picked(restored, offered: SpaceCd.offered(in: restored, withRoot: true))
        }
      case .item(SpaceCdSelection.spacesTab, let index, _, _) where index >= archivedRows.upperBound:
        let row = spacesTab.repositories[index - archivedRows.upperBound]
        selection = SpaceCdSelection(space: row.space, directory: row.choice, tab: SpaceCdSelection.filesTab)
      case .item(SpaceCdSelection.spacesTab, let index, let query, _):
        let picked = spacesTab.spaces[index]
        selection = .picked(
          picked, offered: SpaceCd.offered(in: picked, withRoot: picked.path != inside?.path),
          directory: query.flatMap { SpaceCd.matchingChoice(for: $0, in: picked) })
      case .item(SpaceCdSelection.repositoriesTab, let index, _, let key):
        let (target, choice) =
          index >= offered.count
          ? (elsewhere[index - offered.count].space, elsewhere[index - offered.count].choice)
          : (space, offered[index])
        guard let target else {
          return 0
        }
        if key == SpaceCd.goThereKey.key {
          let directory = SpaceCd.choices(in: target)[choice]
          let goes = SpaceCd.files(from: directory, rootChoice: choice == 0, of: target, switching: switching)
          if let first = SpaceCd.byModification(goes).first {
            try go(to: first.go, in: target, context: context)
            return 0
          }
        }
        selection = SpaceCdSelection(space: target, directory: choice, tab: SpaceCdSelection.filesTab)
      case .item(_, let index, _, _):
        if let space {
          try go(to: files[index], in: space, context: context)
        }
        return 0
      case .stay(let tab, let item):
        landing = (tab, item)
      case .done: return 0
      }
    }
  }

  /// The Spaces tab of `space cd`: every space, then the `archived` ones, each with when it was archived, ranked after
  /// every other match; the repositories of every space searched as well (`SpaceCd.repositoryRows`), with their details.
  private static func spacesPickerTab(_ spaces: [Space], archived: [Space], context: CdContext)
    -> (tab: PickerTab, spaces: [Space], repositories: [SpaceCd.RepositoryRow])
  {
    let labels = spaces.map {
      SpaceCd.aged(
        SpaceStatus.label(of: $0, status: .of($0, settings: context.settings)), SpaceStatus.lastActivity(of: $0))
    }
    let archivedLabels = archived.map {
      SpaceCd.aged("🗄 \($0.directory) (archived)", SpaceMaintenance.archivedAt($0))
    }
    let repositories = SpaceCd.repositoryRows(of: spaces)
    let listed = spaces + archived
    let details = SpaceCd.load(
      keys: spaces.map(SpaceCd.rootKey) + archived.map { "archived:" + $0.path }
        + repositories.map { SpaceCd.choices(in: $0.space)[$0.choice].key },
      cache: context.cache,
      prepare: liveHerdr
    ) { herdr, index in
      index < listed.count
        ? SpaceCd.rootDetails(of: listed[index], herdr: herdr)
        : SpaceCd.details(
          of: repositories[index - listed.count].space, choice: repositories[index - listed.count].choice,
          herdr: herdr)
    }
    let tab = PickerTab(
      title: "Spaces", items: labels + archivedLabels + repositories.map(\.label),
      searchTerms: listed.map(SpaceCd.searchTerms) + repositories.map(\.terms), searchOnlyFrom: listed.count,
      details: details,
      keys: [
        SpaceCd.newKey("new space"), SpaceCd.deleteKey("Archive space (an archived one: delete it for good)"),
      ],
      last: spaces.count..<listed.count)
    return (tab, spaces, repositories)
  }

  /// Returns the `offered` choices of `space`, its root first when offered, then its repositories latest worked on first.
  private static func latestFirst(_ offered: [Int], in space: Space) -> [Int] {
    let choices = SpaceCd.choices(in: space)
    let repositories = offered.filter { $0 != 0 }
    let ordered = SpaceCd.latestFirst(repositories.map { SpaceStatus.lastActivity(ofRepository: choices[$0].path) })
    return offered.filter { $0 == 0 } + ordered.map { repositories[$0] }
  }

  /// The Repositories tab of `space cd` for `space`: its `offered` directories, then the repositories of the other spaces,
  /// searched only (`elsewhere`), with their details.
  private static func repositoriesPickerTab(
    of space: Space, offered: [Int], elsewhere: [SpaceCd.RepositoryRow], context: CdContext
  ) -> PickerTab {
    let choices = SpaceCd.choices(in: space)
    let keys = offered.map { choices[$0].key } + elsewhere.map { SpaceCd.choices(in: $0.space)[$0.choice].key }
    let details = SpaceCd.load(keys: keys, cache: context.cache, prepare: liveHerdr) { herdr, index in
      index < offered.count
        ? SpaceCd.details(of: space, choice: offered[index], herdr: herdr)
        : SpaceCd.details(
          of: elsewhere[index - offered.count].space, choice: elsewhere[index - offered.count].choice, herdr: herdr)
    }
    let terms = SpaceCd.searchTerms(forChoicesIn: space)
    return PickerTab(
      title: "Worktrees",
      items: offered.map {
        $0 == 0
          ? choices[$0].label
          : SpaceCd.aged(
            SpaceCd.worktreeLabel(space.config.repositories[$0 - 1], in: space),
            SpaceStatus.lastActivity(ofRepository: choices[$0].path))
      } + elsewhere.map(\.label),
      searchTerms: offered.map { terms[$0] + " " + choices[$0].label } + elsewhere.map(\.terms),
      searchOnlyFrom: offered.count,
      details: details,
      keys: [
        SpaceCd.goThereKey, SpaceCd.newKey("new worktree from its branch, or another repository"),
        SpaceCd.deleteKey("removes the worktree"),
      ])
  }

  /// ⌃O on the Spaces tab: creates a space as `space create` does, named after `query` when typed, shown in Herdr when
  /// switching (else its path printed, for the shell to go to).
  private static func createFromCd(named query: String?, context: CdContext) throws -> Int32 {
    let name = query?.trimmingCharacters(in: .whitespaces) ?? ""
    let arguments = (name.isEmpty ? [] : [name]) + (context.switching ? ["--show"] : ["--no-show"])
    return try create(
      try Arguments(arguments, valued: valuedOptions), settings: context.settings, prompter: context.prompter)
  }

  /// ⌃O on the Repositories tab: adds the repositories picked to `space`, as `space repositories add` does; returns it.
  private static func addRepositories(to space: Space, context: CdContext) throws -> Space {
    let present = Set(
      space.config.repositories.map { $0.repository.split(separator: "/").suffix(2).joined(separator: "/") })
    let repositories = try requestedRepositories(
      try Arguments([], valued: valuedOptions), settings: context.settings, prompter: context.prompter,
      exclude: present)
    guard !repositories.isEmpty else {
      return space
    }
    return try trackedActions(settings: context.settings, prompter: context.prompter).add(
      to: space, repositories: repositories)
  }

  /// ⌃O on the Agents tab: starts the preferred agent (`$AGENT`, else OpenCode) in `directory` of `space`, in a new tab of
  /// its Herdr space, focused.
  private static func startAgent(in space: Space, directory: String) throws {
    try requireHerdr("Starting an agent")
    let herdr = LiveHerdr()
    let tool = SpaceRun.agent(preferred: ProcessInfo.processInfo.environment["AGENT"])
    let reply = try herdr.open(
      space, directory: directory, argv: SpaceRun.agentProgram(tool: tool), tabName: nil, window: nil)
    if let terminal = SpaceRun.terminal(inReply: reply) {
      try herdr.focus(terminal: terminal)
    }
    activateHerdr()
  }

  /// ⌃N on a worktree of the Worktrees tab: a new worktree of its repository on a new branch, named as asked (the branch
  /// template's offered), started from the base asked: its branch by default, else `origin/HEAD`.
  private static func newWorktree(from worktree: SpaceRepository, in space: Space, context: CdContext) throws -> Space {
    let worktrees = SpaceWorktrees(actions: trackedActions(settings: context.settings, prompter: context.prompter))
    let current = SpaceWorktrees.branch(of: worktree, in: space)
    let bases: [SpaceWorktrees.Base] = (current.map { [.branch($0)] } ?? []) + [.originHead]
    let items = bases.map { base -> String in
      switch base {
      case .branch(let name): return "\(name) (the highlighted worktree's branch)"
      case .originHead: return "origin/HEAD"
      }
    }
    let picked = try context.prompter.pickOne(
      "Base of the new branch", items: items + ["Another repository instead…"], preselected: 0)
    guard bases.indices.contains(picked) else {
      return try addRepositories(to: space, context: context)
    }
    let base = bases[picked]
    let branch = try context.prompter.text(
      "New branch of \(worktree.repository)", initial: worktrees.suggestedBranch(of: worktree, in: space)
    ).trimmingCharacters(in: .whitespaces)
    guard !branch.isEmpty else {
      throw PromptCancelled("Cancelled: no branch")
    }
    return try worktrees.add(branch, from: base, of: worktree, in: space)
  }

  /// ⌃D on a worktree of the Worktrees tab: removes it once confirmed, its branch kept, asking again when it has
  /// uncommitted changes; returns the space, nil when not removed.
  private static func removeWorktree(_ worktree: SpaceRepository, in space: Space, context: CdContext) throws -> Space?
  {
    let branch = SpaceWorktrees.branch(of: worktree, in: space).map { ", keeping \($0)" } ?? ""
    guard try context.prompter.confirm("Remove the worktree \(worktree.path)\(branch)?", default: false) else {
      return nil
    }
    let dirty = SpaceWorktrees.isDirty(worktree, in: space)
    if dirty {
      let choice = try context.prompter.pickOne(
        "\(worktree.path) has uncommitted changes", items: ["Remove it anyway, losing them", "Keep it"],
        preselected: 1)
      guard choice == 0 else {
        return nil
      }
    }
    let worktrees = SpaceWorktrees(actions: trackedActions(settings: context.settings, prompter: context.prompter))
    return try worktrees.remove(worktree, in: space, force: dirty)
  }

  /// ⌃D on the Agents tab: ends the agent's terminal once confirmed, its session kept to resume (⏎ on it later); a
  /// closed session is already suspended.
  private static func suspend(_ agent: SpaceCd.Agent, context: CdContext) throws {
    guard case .focus(let member) = agent.go else {
      printError("Already suspended: ⏎ on it resumes it")
      return
    }
    let label = SpaceCd.label(agent, withSpace: true)
    guard try context.prompter.confirm("Suspend \(label)? ⏎ on its session resumes it.", default: true) else {
      return
    }
    try HcSocket.kill(member.terminal.address)
    try HcSocket.remove(member.terminal.address)
  }

  /// Deletes the archived `space` for good once confirmed, its directory removed and the history of the spaces
  /// committed; returns whether it was.
  private static func deleteArchived(_ space: Space, settings: SpacesSettings, prompter: Prompter) throws -> Bool {
    guard
      try prompter.confirm("Delete the archived \(space.directory) for good? It cannot be restored.", default: false)
    else {
      return false
    }
    try FileManager.default.removeItem(atPath: space.path)
    printError("Deleted \(Paths.abbreviate(space.path))")
    SpacesHistory(root: SpaceStore(root: settings.root).root, report: printError).commit(
      "delete archived \(space.directory)")
    return true
  }

  /// Restores the archived `space` once confirmed (`space restore`), returning it; nil when not confirmed.
  private static func restore(_ space: Space, settings: SpacesSettings, prompter: Prompter) throws -> Space? {
    guard try prompter.confirm("Restore the archived \(space.directory), with its worktrees?", default: true) else {
      return nil
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    return try SpaceRemoval(actions: actions, terminals: HerdrTerminals()).restore(space)
  }

  /// What every `cd` picker needs besides its rows.
  private struct CdContext {
    var cache: SpaceCdCache
    var settings: SpacesSettings
    var prompter: Prompter
    var switching: Bool
    /// Whether it runs in the shell of this Herdr terminal (`$HC_TERMINAL_ID`), which `cd`s to the directory printed,
    /// rather than for `--terminal`, e.g. nailgun's picker.
    var fromShell: Bool
  }

  /// What a `cd` picker picked: an item of one of its first tabs (Spaces, Repositories, Files), an archived space, else
  /// `done` once a row of another tab was acted on.
  private enum Picked {
    case item(tab: Int, Int, query: String?, key: String? = nil)
    /// ⌃N on the Agents tab: an agent to start in the space, nil when none is picked.
    case newAgent(Space?)
    /// ⌃D on the Agents tab: the agent to suspend, and where it is listed.
    case suspend(SpaceCd.Agent, tab: Int, item: Int)
    /// An action done in the picker, e.g. a PR merged: back to the picker on that row.
    case stay(tab: Int, item: Int)
    /// ⌃R on any tab: the root of the space, of the tab and item highlighted when no space is picked.
    case root(tab: Int, item: Int)
    case done
  }

  /// Picks in `tabs`, the `selected` one shown first (its `highlighted` row, when given), then in the tabs of `agents`
  /// and their other panes (`SpaceCd.agentTabs`), and of the PRs, tickets and other URLs of `links`
  /// (`SpaceCd.linkTabs`), acting on the row picked in the agents and links ones: focusing or resuming a terminal,
  /// opening a URL in the browser, merging a PR (⌃E) or transitioning a ticket (⌃T), the last two back in the picker.
  private static func pick(
    _ title: String, tabs first: [PickerTab], selected: Int, highlighted: (tab: Int, item: Int)?,
    agents: [SpaceCd.Agent], links: [SpaceCd.Link], withSpace: Bool, context: CdContext, scope: Space?
  ) throws -> Picked {
    let prompter = context.prompter
    let groups = SpaceCd.agentTabs.map { group in (title: group.title, rows: agents.filter(group.keeps)) }
    let agentTabs = groups.enumerated().map { index, group in
      PickerTab(
        title: group.title, items: group.rows.map { SpaceCd.label($0, withSpace: withSpace) },
        keys: index == 0
          ? [
            SpaceCd.newKey("starts an agent" + (scope.map { " in \($0.displayName)" } ?? "")),
            SpaceCd.deleteKey("suspends the agent"),
          ] : [])
    }
    let linkGroups = SpaceCd.linkTabs.map { group in links.filter { $0.kind == group.kind } }
    let linkTabs = zip(SpaceCd.linkTabs, linkGroups).map { group, rows in
      PickerTab(
        title: group.title, items: rows.map { SpaceCd.label($0, withSpace: withSpace) },
        searchTerms: rows.map(SpaceCd.searchTerms),
        details: details(of: rows, kind: group.kind, context: context),
        keys: SpaceCd.keys(of: group.kind))
    }
    var tabs = SpaceCd.counted(first + agentTabs + linkTabs).map { tab in
      var withRoot = tab
      withRoot.keys += [SpaceCd.spaceRootKey, SpaceCd.copyKey]
      return withRoot
    }
    if let highlighted, tabs.indices.contains(highlighted.tab) {
      tabs[highlighted.tab].highlighted = min(highlighted.item, max(tabs[highlighted.tab].items.count - 1, 0))
    }
    let picked = try prompter.pickOne(title, tabs: tabs, selected: selected)
    if picked.key == SpaceCd.spaceRootKey.key {
      return .root(tab: picked.tab, item: picked.item)
    }
    switch picked.tab {
    case 0..<first.count:
      return .item(tab: picked.tab, picked.item, query: picked.query, key: picked.key)
    case first.count..<(first.count + agentTabs.count):
      let rows = groups[picked.tab - first.count].rows
      if picked.key == SpaceCd.newKey("").key {
        return .newAgent(scope ?? (rows.indices.contains(picked.item) ? rows[picked.item].space : nil))
      }
      if picked.key == "d" {
        return .suspend(rows[picked.item], tab: picked.tab, item: picked.item)
      }
      let agent = rows[picked.item]
      if picked.key == SpaceCd.copyKey.key {
        copy(SpaceCd.path(of: agent.go))
        return .stay(tab: picked.tab, item: picked.item)
      }
      try go(to: agent.go, in: agent.space, context: context)
    default:
      let link = linkGroups[picked.tab - first.count - agentTabs.count][picked.item]
      if picked.key == SpaceCd.copyKey.key {
        copy(link.url)
        return .stay(tab: picked.tab, item: picked.item)
      } else if picked.key == SpaceCd.mergeKey.key, link.kind == .pullRequest {
        try merge(link, context: context)
        return .stay(tab: picked.tab, item: picked.item)
      } else if picked.key == "t", let task = link.task {
        let transitions = SpaceTransitions(
          trackers: Trackers.live(defaultName: context.settings.defaultTracker), prompter: prompter,
          report: printError)
        _ = try transitions.transition(task.key, tracker: task.tracker, filter: nil)
        return .stay(tab: picked.tab, item: picked.item)
      } else {
        try SpaceCd.openURL(link.url)
      }
    }
    return .done
  }

  /// Copies `text`, a path or a URL, saying so; or says there is none.
  private static func copy(_ text: String?) {
    guard let text, !text.isEmpty else {
      printError("Nothing to copy there")
      return
    }
    do {
      try TerminalClipboard.copy(text)
      printError("Copied \(text)")
    } catch {
      printError("Could not copy \(text): \(error)")
    }
  }

  /// Merges the PR `link` once confirmed, as `space merge` does (now when ready, else `--auto`), then syncs its space.
  private static func merge(_ link: SpaceCd.Link, context: CdContext) throws {
    guard try context.prompter.confirm("Merge \(link.label)?", default: true) else {
      return
    }
    mergeOne(link.url)
    let store = SpaceStore(root: context.settings.root)
    _ = try networkSync(settings: context.settings, prompter: context.prompter).sync(link.space, store: store)
  }

  /// Returns the details of the PRs (`gh pr view`) or tickets (their tracker's) `links`, fetched once shown; nil for
  /// the other URLs.
  private static func details(of links: [SpaceCd.Link], kind: SpaceCd.Link.Kind, context: CdContext)
    -> PickerDetails?
  {
    let tracker = context.settings.defaultTracker
    switch kind {
    case .pullRequest:
      let urls = links.map(\.url)
      return SpaceCd.loadOnDemand(keys: urls.map { "pr:" + $0 }, cache: context.cache) {
        SpaceCd.pullRequestDetails(urls[$0])
      }
    case .ticket:
      let tasks = links.compactMap(\.task)
      return SpaceCd.loadOnDemand(keys: links.map { "ticket:" + $0.url }, cache: context.cache) { index in
        let task = tasks[index]
        do {
          return try Trackers.live(defaultName: tracker).tracker(task.tracker).details(of: task.key)
        } catch {
          return "Could not read \(task.key): \(error)"
        }
      }
    case .context:
      return nil
    }
  }

  /// Goes to `go` of `space`: prints the directory for the shell to `cd` to (a file's, opened with `nailgun open`, unless
  /// `switching`), or acts in Herdr, printing nothing; a directory of the space of this Herdr terminal's shell is printed
  /// for it to `cd` to, rather than shown in another pane or a new tab.
  private static func go(to go: SpaceCd.Go, in space: Space, context: CdContext) throws {
    let herdr = LiveHerdr()
    switch go {
    case .cd(let path):
      print(path)
    case .show(let path)
    where context.fromShell && terminalSpace(SpaceStore(root: context.settings.root))?.path == space.path:
      print(path)
    case .show(let path):
      try showInHerdr(space, directory: path, focus: true)
    case .open(let path):
      let directory = (path as NSString).deletingLastPathComponent
      try open(file: path, in: directory)
      if !context.switching {
        print(directory)
      }
    case .focus(let member) where member.shown:
      try herdr.focus(terminal: member.terminal.address)
    case .focus(let member) where member.tab != nil:
      try HerdrSocket.run("agent.focus", arguments: ["terminal": member.terminal.address])
    case .focus(let member):
      _ = try SpaceAdopt().adopt([member.terminal.address], into: space, name: "")
      printError("\(member.terminal.address) had no pane: moved it to a new tab of \(space.displayName)")
    case .resume(let session):
      try reopen([session], in: space, herdr: herdr)
    }
    if go.actsInHerdr {
      activateHerdr()
    }
  }

  /// Brings the Herdr app to the front on macOS, e.g. once `space cd` from nailgun's picker focused a terminal there.
  private static func activateHerdr() {
    #if os(macOS)
      do {
        try Shell.run("open", ["-a", "Herdr"])
      } catch {
        printError("Could not bring Herdr to the front: \(error)")
      }
    #endif
  }

  /// Opens `file` with `nailgun open`, else in `$EDITOR` (`vi` by default) on the terminal, stdout being the directory
  /// printed for the shell.
  static func open(file: String, in directory: String) throws {
    if Shell.has("nailgun") {
      _ = try Shell.runAttached("nailgun", ["open", file], in: directory, output: STDERR_FILENO)
      return
    }
    let terminal = FileHandle(forUpdatingAtPath: "/dev/tty")
    let editor = ProcessInfo.processInfo.environment["EDITOR"].flatMap { $0.isEmpty ? nil : $0 } ?? "vi"
    _ = try Shell.runAttached(
      "/bin/sh", ["-c", editor + " \"$1\"", "sh", file], in: directory,
      output: terminal?.fileDescriptor ?? STDERR_FILENO)
    try terminal?.close()
  }

  /// Returns the one space holding the current directory, else, when none does (e.g. at the home directory), the space of
  /// this Herdr terminal (`terminalSpace`); nil with `all` or when several hold it.
  private static func currentSpace(_ store: SpaceStore, all: Bool) -> Space? {
    guard !all else {
      return nil
    }
    let holding = store.which(FileManager.default.currentDirectoryPath, homeRoot: false)
    return holding.count == 1 ? holding[0].space : holding.isEmpty ? terminalSpace(store) : nil
  }

  /// Returns the space of this Herdr terminal (`$HC_TERMINAL_ID`): its `jm.space` label, else the space whose Herdr
  /// space shows it; nil outside Herdr.
  static func terminalSpace(_ store: SpaceStore) -> Space? {
    return terminalSpace(store, terminal: ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? "")
  }

  /// Returns the space of the Herdr terminal `terminal`, see `terminalSpace(_:)`.
  static func terminalSpace(_ store: SpaceStore, terminal: String) -> Space? {
    guard !terminal.isEmpty, HcSocket.isAvailable, HerdrSocket.isAvailable, let layout = try? LiveHerdr().layout()
    else {
      return nil
    }
    let label = (try? HcSocket.terminal(terminal))?.details.labels?["jm.space"]
    return layout.space(ofTerminal: terminal, label: label, among: store.list())
  }

  /// Returns the Herdr terminals of this machine with their notes, nil when Herdr is not running.
  @Sendable private static func liveHerdr() -> SpaceHerdr? {
    guard HcSocket.isAvailable, HerdrSocket.isAvailable, let terminals = try? HcSocket.terminals(),
      let layout = try? LiveHerdr().layout()
    else {
      return nil
    }
    return SpaceHerdr(
      layout: layout,
      terminals: terminals.map {
        SpaceHerdr.Terminal(
          address: $0.address, labels: $0.details.labels ?? [:],
          directory: $0.details.cwd ?? $0.details.foreground?.cwd,
          parent: $0.parent, agent: $0.terminal.agent, status: $0.status?.state)
      })
  }

  /// Runs `space git <arguments>`: runs git with `arguments` in each repository of the one space holding the current directory
  /// (what the shell's `git` does at a space directory that is not itself a repository), or, at a terminal with several, in
  /// those picked (`SpaceGitEach.choices`), each output under a header, after a warning when several, git's own pager off; at a terminal, the outputs of a command git pages (`SpaceGitEach.pagedCommands`) go
  /// through one `less`. Fails when a run fails, with the last failing status.
  static func gitEach(_ arguments: [String], settings: SpacesSettings) throws -> Int32 {
    let cwd = FileManager.default.currentDirectoryPath
    guard let space = SpaceStore(root: settings.root).holding(cwd) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(cwd)) is not in a space")
    }
    let each = SpaceGitEach(space: space)
    var targets = each.targets
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "The space \(space.displayName) has no repositories")
    }
    if targets.count > 1, TerminalPrompter.isInteractive() {
      let choices = each.choices(arguments)
      targets = choices[try TerminalPrompter().pickOne("Run git in", items: choices.map(\.label))].targets
    }
    if targets.count > 1 {
      let warning = each.warning(arguments, count: targets.count)
      printError(isatty(STDERR_FILENO) == 1 ? "\u{1B}[33m\(warning)\u{1B}[0m" : warning)
    }
    let first = targets[0].path
    let expanded = SpaceGitLog.expandAlias(arguments) {
      try? SpaceGit.git(["config", "--get", "alias." + $0], in: first)
    }
    let color = isatty(STDOUT_FILENO) == 1
    let pager =
      color && SpaceGitEach.command(expanded).map(SpaceGitEach.pagedCommands.contains) == true
      ? try startPager() : nil
    if SpaceGitLog.parts(expanded, isRev: { _ in false }) != nil {
      let status = try interleavedLog(expanded, targets: targets, pager: pager, color: color)
      if let pager {
        AttachedProcess.close(pager.input)
        pager.process.wait()
      }
      return status
    }
    let gitArguments = pager == nil ? arguments : ["-c", "color.ui=always"] + arguments
    var status: Int32 = 0
    for (index, target) in targets.enumerated() {
      if let pager, !pager.process.isRunning {
        break
      }
      let separator = index == 0 ? "" : "\n"
      let header = Array((separator + SpaceGitEach.header(target, color: color) + "\n").utf8)
      _ = write(pager?.input ?? STDOUT_FILENO, header, header.count)
      let code = try Shell.runAttached(
        "git", gitArguments, in: target.path, environment: SpaceGitEach.environment(color: pager != nil),
        output: pager?.input)
      if code != 0 {
        status = code
      }
    }
    if let pager {
      AttachedProcess.close(pager.input)
      pager.process.wait()
    }
    return status
  }

  /// Runs the `git log` of `arguments` in every repository of `targets` at once, writing their commits interleaved, newest
  /// first, each under its repository's name (see `SpaceGitLog`), to `pager` else stdout: each repository lists its commits
  /// through a pipe, and a commit is only shown once the pager reads that far, so nothing streams forever.
  private static func interleavedLog(
    _ arguments: [String], targets: [SpaceGitEach.Target], pager: (process: AttachedProcess, input: Int32)?,
    color: Bool
  ) throws -> Int32 {
    guard let git = Shell.which("git") else {
      throw SpaceStore.Failure(description: "git not found")
    }
    let environment = ProcessInfo.processInfo.environment.merging(SpaceGitEach.environment(color: color)) { $1 }
    var listers:
      [(target: SpaceGitEach.Target, parts: SpaceGitLog.Parts, process: AttachedProcess, lines: LineReader)] =
        []
    defer {
      for lister in listers {
        AttachedProcess.close(lister.lines.descriptor)
        kill(lister.process.pid, SIGTERM)
        lister.process.wait()
      }
    }
    for target in targets {
      let isRev = { (word: String) in
        (try? SpaceGit.git(
          ["rev-parse", "--verify", "--quiet", "--end-of-options", word + "^{commit}"], in: target.path))
          != nil
      }
      let isPath = { (word: String) in FileManager.default.fileExists(atPath: target.path + "/" + word) }
      guard let parts = SpaceGitLog.parts(arguments, isRev: isRev, isPath: isPath),
        let ends = AttachedProcess.makePipe()
      else {
        continue
      }
      let process = try AttachedProcess(
        path: git, arguments: parts.listing, in: target.path, environment: environment, output: ends.write)
      AttachedProcess.close(ends.write)
      listers.append((target, parts, process, LineReader(descriptor: ends.read)))
    }
    let nextCommit = { (lines: LineReader) -> SpaceGitLog.Commit? in
      while let line = lines.next() {
        if let commit = SpaceGitLog.Commit(line: line) {
          return commit
        }
      }
      return nil
    }
    var heads = listers.map { nextCommit($0.lines) }
    let output = pager?.input ?? STDOUT_FILENO
    signal(SIGPIPE, SIG_IGN)
    let colored = color ? ["-c", "color.ui=always"] : []
    var status: Int32 = 0
    var shown = 0
    while let index = SpaceGitLog.next(heads), let commit = heads[index] {
      if let pager, !pager.process.isRunning {
        break
      }
      let lister = listers[index]
      let header = Array(((shown == 0 ? "" : "\n") + SpaceGitEach.header(lister.target, color: color) + "\n").utf8)
      // The reader is gone (the pager quit, `head` had enough): stop, rather than run through every commit.
      guard write(output, header, header.count) >= 0 else {
        break
      }
      let code = try Shell.runAttached(
        "git", colored + lister.parts.showing(commit.hash), in: lister.target.path,
        environment: SpaceGitEach.environment(color: color),
        output: output)
      if code != 0 {
        status = code
      }
      shown += 1
      heads[index] = nextCommit(lister.lines)
    }
    return status
  }

  /// Starts `less` reading what is written to the returned `input`, see `SpaceGitEach.pagerLess`; nil without it.
  private static func startPager() throws -> (process: AttachedProcess, input: Int32)? {
    guard let path = Shell.which("less") else {
      return nil
    }
    guard let ends = AttachedProcess.makePipe() else {
      return nil
    }
    var environment = ProcessInfo.processInfo.environment
    environment["LESS"] = SpaceGitEach.pagerLess(environment["LESS"])
    signal(SIGPIPE, SIG_IGN)
    let process = try AttachedProcess(
      path: path, arguments: [], in: FileManager.default.currentDirectoryPath, environment: environment,
      input: ends.read)
    AttachedProcess.close(ends.read)
    return (process, ends.write)
  }

  private static func directory(_ arguments: Arguments) -> String {
    let cwd = FileManager.default.currentDirectoryPath
    return Paths.resolve(arguments.positionals.first ?? cwd, base: cwd)
  }
}

/// Reads the lines written to a file descriptor, one at a time, as they come.
private final class LineReader {
  let descriptor: Int32
  private var buffer: [UInt8] = []
  private var ended = false

  init(descriptor: Int32) {
    self.descriptor = descriptor
  }

  /// Returns the next line without its newline, waiting for it; nil once the writer is done.
  func next() -> String? {
    while true {
      if let newline = buffer.firstIndex(of: 10) {
        let line = String(decoding: buffer[..<newline], as: UTF8.self)
        buffer.removeSubrange(...newline)
        return line
      }
      if ended {
        guard !buffer.isEmpty else {
          return nil
        }
        defer { buffer = [] }
        return String(decoding: buffer, as: UTF8.self)
      }
      var chunk = [UInt8](repeating: 0, count: 4096)
      let count = read(descriptor, &chunk, chunk.count)
      if count > 0 {
        buffer += chunk[..<count]
      } else if count < 0 && errno == EINTR {
        continue
      } else {
        ended = true
      }
    }
  }
}
