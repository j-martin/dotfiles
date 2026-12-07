import Foundation

/// `space show`, `space close`, `space label`, `space holding`, `space ticket` and `space git`: what the shell
/// wrappers (`msc`, `msr`, `msg`, `gnc`, `gw`, `git`...) need of a space and its Herdr space, so they only `cd`.
extension SpaceCLI {
  /// Runs `space show <space> [folder]`: selects the Herdr space of the space, else opens one named after it with a
  /// shell in the folder, its `start` by default (a review space's PR worktree), when the Herdr app is installed.
  /// Prints the folder first, for the shell to `cd` to even when Herdr fails.
  static func show(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    guard let name = arguments.positionals.first else {
      throw SpaceStore.Failure(description: "space show needs a space")
    }
    guard let space = SpaceStore(root: settings.root).find(name) else {
      throw SpaceStore.Failure(description: "No space \(name)")
    }
    let folder = arguments.positionals.dropFirst().first.map(Paths.expand) ?? space.start
    print(folder)
    if HerdrSocket.isAvailable {
      let herdr = LiveHerdr()
      let window = try herdr.layout()
      if let shown = window.space(of: space, labeled: []) {
        try herdr.select(shown.id)
      } else {
        printError("Opening the Herdr space \(space.displayName)")
        _ = try herdr.open(space, folder: folder, argv: [], tabName: nil, window: window)
      }
    }
    return 0
  }

  /// Runs `space close <space>`: closes the Herdr space of the space, when the Herdr app is installed. The space may
  /// be a path already removed, e.g. by `space rm`.
  static func close(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    guard let name = arguments.positionals.first else {
      throw SpaceStore.Failure(description: "space close needs a space")
    }
    guard HerdrSocket.isAvailable else {
      return 0
    }
    let store = SpaceStore(root: settings.root)
    let space = store.find(name) ?? store.load(Paths.expand(name))
    let herdr = LiveHerdr()
    if let shown = try herdr.layout().space(of: space, labeled: []) {
      try herdr.close(shown.id)
    }
    return 0
  }

  /// Runs `space label [folder]`: labels this Herdr terminal (`$HC_TERMINAL_ID`) `jm.space=<space>` with the one
  /// space holding the folder, the current one by default, so jm-tidy keeps it there. Does nothing outside Herdr or
  /// when no single space holds it.
  static func label(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    guard let terminal = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"], !terminal.isEmpty,
      HcSocket.isAvailable,
      let space = SpaceStore(root: settings.root).holding(folder(arguments))
    else {
      return 0
    }
    do {
      try HcSocket.label(terminal, ["jm.space": space.path])
    } catch {
      printError("Could not label \(terminal) with its space: \(error)")
    }
    return 0
  }

  /// Runs `space holding [folder]`: prints the folder and the name, tab separated, of the one space holding the
  /// folder, the current one by default, a `root: ~` space not counting; fails when none or several do.
  static func holding(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    guard let space = SpaceStore(root: settings.root).holding(folder(arguments)) else {
      return 1
    }
    print(space.path + "\t" + space.displayName)
    return 0
  }

  /// Runs `space ticket [folder]`: prints the ticket of the one space holding the folder, the current one by
  /// default; fails when none does or it has no ticket.
  static func ticket(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    guard let ticket = SpaceStore(root: settings.root).holding(folder(arguments))?.ticket else {
      return 1
    }
    print(ticket)
    return 0
  }

  /// Runs `space git <arguments>`: runs git with `arguments` in each repo of the one space holding the current folder
  /// (what the shell's `git` does at a space folder that is not itself a repo), each output under a header, after a
  /// warning. Fails when a run fails, with the last failing status.
  static func gitEach(_ arguments: [String], settings: SpacesSettings) throws -> Int32 {
    let cwd = FileManager.default.currentDirectoryPath
    guard let space = SpaceStore(root: settings.root).holding(cwd) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(cwd)) is not in a space")
    }
    let each = SpaceGitEach(space: space)
    let targets = each.targets
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "The space \(space.displayName) has no repos")
    }
    let warning = each.warning(arguments, count: targets.count)
    printError(isatty(STDERR_FILENO) == 1 ? "\u{1B}[33m\(warning)\u{1B}[0m" : warning)
    let color = isatty(STDOUT_FILENO) == 1
    var status: Int32 = 0
    for (index, target) in targets.enumerated() {
      let separator = index == 0 ? "" : "\n"
      FileHandle.standardOutput.write(Data((separator + SpaceGitEach.header(target, color: color) + "\n").utf8))
      let code = try Shell.runAttached("git", arguments, in: target.path)
      if code != 0 {
        status = code
      }
    }
    return status
  }

  private static func folder(_ arguments: Arguments) -> String {
    let cwd = FileManager.default.currentDirectoryPath
    return Paths.resolve(arguments.positionals.first ?? cwd, base: cwd)
  }
}
