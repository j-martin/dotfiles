import Foundation

/// `space run`, `space target` and `space open`: running programs in the Herdr space of a space (what `hrun` uses).
extension SpaceCLI {
  /// Runs `space run [--command] [--] [directory] [command...]`: see `SpaceRun.request`, `--command` telling a single word
  /// is a command the shell knows, e.g. an alias. Opens a terminal running the command (a shell without) in a new tab
  /// of the Herdr space of the directory's space, with a shell pane below it when there is a command. When this terminal
  /// is already in that Herdr space and running here is picked, prints the directory then the command, for the shell to
  /// `cd` and run, since a program cannot change its shell's directory.
  static func runInSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let environment = ProcessInfo.processInfo.environment
    let store = SpaceStore(root: settings.root)
    let cwd = environment["PWD"] ?? FileManager.default.currentDirectoryPath
    let request = try SpaceRun.request(
      arguments.positionals,
      exists: { FileManager.default.fileExists(atPath: absolute($0, in: cwd)) },
      isDirectory: { isDirectory(absolute($0, in: cwd)) },
      isCommand: { arguments.flag("command") || Shell.which($0) != nil })
    var directory = cwd
    var command: [String] = []
    switch request {
    case .pick(let query):
      (directory, command) = try pickRun(
        query: query, settings: settings, prompter: prompter, agent: environment["AGENT"],
        dotfilesAgent: environment["DOTFILES_AGENT"])
    case .run(let given, let rest):
      directory = given.map { absolute($0, in: cwd) } ?? cwd
      command = rest
    }
    let (space, target) = try spaceTarget(of: directory, settings: settings, prompter: prompter)
    let herdr = LiveHerdr()
    let window = try? herdr.layout()
    if let terminal = environment["HC_TERMINAL_ID"], window?.space(of: space, labeled: [])?.shows(terminal) == true {
      let here = try prompter.pickOne("Already in this space, run in", items: ["This pane", "A new tab"])
      if here == 0 {
        print(target)
        print(SpaceRun.quoted(command))
        return 0
      }
    }
    printError("Running \(command.isEmpty ? "a shell" : SpaceRun.quoted(command)) in the space \(space.displayName)")
    let shell = environment["SHELL"] ?? "/bin/zsh"
    let reply = try herdr.open(
      space, directory: target, argv: SpaceRun.program(command: command, shell: shell), tabName: nil, window: window)
    if !command.isEmpty, let terminal = SpaceRun.terminal(inReply: reply) {
      try herdr.splitShellBelow(terminal, shell: shell)
    }
    return 0
  }

  /// Runs `space target [directory]`: prints the space directory and the directory to run in, tab separated, see
  /// `spaceTarget`.
  static func printTarget(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let cwd = ProcessInfo.processInfo.environment["PWD"] ?? FileManager.default.currentDirectoryPath
    let directory = arguments.positionals.first.map { absolute($0, in: cwd) } ?? cwd
    let (space, target) = try spaceTarget(of: directory, settings: settings, prompter: prompter)
    print(space.path + "\t" + target)
    return 0
  }

  /// Runs `space open [space] [directory] [--] [argv...]`: opens a terminal in the directory (its `start` by default) running
  /// `argv` (a shell without) in the Herdr space of the space (a new tab named `$__AGENT_TAB_NAME` when set), see
  /// `LiveHerdr.open`, and prints Herdr's reply. Ensures `catchall` exists when named. Without a space, the current
  /// one, else the one picked.
  static func openInHerdr(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    var positionals = arguments.positionals
    if positionals.isEmpty {
      positionals = [try currentSpace(arguments, settings: settings, prompter: prompter).path]
    }
    let target = try SpaceRun.openTarget(positionals, in: SpaceStore(root: settings.root))
    let reply = try LiveHerdr().open(
      target.space, directory: target.directory, argv: target.argv,
      tabName: ProcessInfo.processInfo.environment["__AGENT_TAB_NAME"], window: nil)
    print(reply)
    return 0
  }

  /// Runs `space adopt <space> <terminal>... [--tab <id>] [--name <tab name>]`: moves the running terminals into the
  /// Herdr space of the space (see `SpaceAdopt`) and prints where they went as JSON, `{"space", "tab", "opened"}`.
  static func adopt(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    guard arguments.positionals.count >= 2 else {
      throw SpaceStore.Failure(description: "space adopt needs a space and terminals")
    }
    let store = SpaceStore(root: settings.root)
    guard let space = store.find(arguments.positionals[0]) else {
      throw SpaceStore.Failure(description: "No space \(arguments.positionals[0])")
    }
    let result = try SpaceAdopt().adopt(
      Array(arguments.positionals.dropFirst()), into: space, tab: arguments.value("tab"), name: arguments.value("name"))
    print(String(decoding: try JSONEncoder().encode(result), as: UTF8.self))
    return 0
  }

  /// Runs `space scratch [--] <prompt...>`: asks the title of a new scratch space, prefilled with the prompt's first
  /// words (`SpaceScratch.title`), creates `scratch <title>` without repositories, the time naming it when the title is
  /// empty, then opens a tab of its Herdr space starting an agent on the prompt (`SpaceScratch.program`), focused once
  /// started, and prints its directory. What the clipboard picker's scratch agent runs.
  static func scratch(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let prompt = arguments.positionals.joined(separator: " ")
    guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw SpaceStore.Failure(description: "space scratch needs a prompt")
    }
    var title = try prompter.text("Scratch space title", initial: SpaceScratch.title(prompt: prompt))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty {
      let formatter = DateFormatter()
      formatter.dateFormat = "HHmm"
      title = formatter.string(from: Date())
    }
    let space = try trackedActions(settings: settings, prompter: prompter).create(
      typed: "scratch " + title, repositories: [])
    let herdr = LiveHerdr()
    let reply = try herdr.open(
      space, directory: space.path, argv: SpaceScratch.program(prompt: prompt), tabName: nil, window: nil)
    focus(reply, herdr: herdr)
    print(space.path)
    return 0
  }

  /// Runs `space intake [--details <text>] [--dry-run] [input...]` (`space from` before): opens a tab named `intake`
  /// in the Herdr space of the `intake` space, in a new directory of it (`SpaceIntake.directory`), running Claude on the
  /// brief of the request (`SpaceIntake.brief`), and focuses it; see `intakeRequest` for what it asks. `--dry-run`
  /// prints the brief instead.
  static func intake(_ arguments: Arguments, settings: SpacesSettings, program: String, prompter: Prompter) throws
    -> Int32
  {
    let personal = currentMachineEnv() != "work"
    let (input, details) = try intakeRequest(arguments, prompter: prompter, personal: personal)
    let brief = SpaceIntake.brief(
      input: input, details: details, command: program, instructions: settings.intakeInstructions, personal: personal)
    if arguments.flag("dry-run") {
      print(brief)
      return 0
    }
    try requireHerdr("space create intake")
    let store = SpaceStore(root: settings.root)
    let space = try store.ensureUndated(
      SpaceIntake.space, text: "# The intake agents (`space create intake`), each in its own directory.\n")
    let directory = space.path + "/" + SpaceIntake.directory(input: input, date: Date())
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let agent = SpaceIntake.agent(preferred: ProcessInfo.processInfo.environment["AGENT"])
    let herdr = LiveHerdr()
    let reply = try herdr.open(
      space, directory: directory, argv: SpaceIntake.program(brief: brief, agent: agent), tabName: SpaceIntake.tabName,
      window: nil)
    focus(reply, herdr: herdr)
    printError("Started the intake agent (\(agent)) in \(Paths.abbreviate(directory))")
    return 0
  }

  /// Returns this machine's env (`$MISE_ENV`, else `MachineEnv.current()`, else `personal`).
  private static func currentMachineEnv() -> String {
    return MachineEnv.resolved()
  }

  /// Returns the request of `space create intake` and its details: without a request, it is asked first (unless
  /// `--dry-run`), a blank answer starting nothing; nailgun's UI (`--prompts json`) is asked for the details, empty for
  /// none, unless given.
  static func intakeRequest(_ arguments: Arguments, prompter: Prompter, personal: Bool = false) throws
    -> (input: String, details: String?)
  {
    var input = arguments.positionals.joined(separator: " ")
    if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !arguments.flag("dry-run") {
      let prompt = personal ? "Request: a URL or text" : "Request: a Slack URL, a URL or text"
      input = try prompter.text(prompt, initial: "")
      guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw SpaceStore.Failure(description: "No request: nothing started")
      }
    }
    var details = arguments.value("details")
    if details == nil, prompter is JSONPrompter, !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      details = try prompter.text("Details for the intake agent (optional)", initial: "")
    }
    return (input, details)
  }

  /// Runs `space agents handoff [space] [--space <space>] [--close-caller] [--dry-run]`: opens a tab in the Herdr
  /// space of the space (the current one by default) running the preferred agent (`$AGENT`, else `opencode`) at its
  /// root on `SpaceIntake.handoffPrompt`, focuses it, and prints the space's path; `--close-caller` then ends this
  /// Herdr terminal (`$HC_TERMINAL_ID`). `--dry-run` prints the space, the directory and the program instead.
  static func handoff(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    let agent = SpaceIntake.agent(preferred: ProcessInfo.processInfo.environment["AGENT"])
    let argv = SpaceIntake.handoffProgram(name: space.displayName, agent: agent)
    if arguments.flag("dry-run") {
      print(space.path)
      print(space.root)
      print(SpaceRun.quoted(argv))
      return 0
    }
    try requireHerdr("space handoff")
    let caller = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"].flatMap { $0.isEmpty ? nil : $0 }
    if arguments.flag("close-caller"), caller == nil || !HcSocket.isAvailable {
      throw SpaceStore.Failure(
        description: "--close-caller ends the Herdr terminal running it: run it in one ($HC_TERMINAL_ID is not set)")
    }
    let herdr = LiveHerdr()
    let reply = try herdr.open(space, directory: space.root, argv: argv, tabName: nil, window: nil)
    focus(reply, herdr: herdr)
    printError("Handed off to an agent in \(space.displayName)")
    print(space.path)
    guard arguments.flag("close-caller"), let caller else {
      return 0
    }
    fflush(nil)
    try HcSocket.kill(caller)
    try? HcSocket.remove(caller)
    return 0
  }

  /// Throws unless Herdr's app socket is there, `command` naming what needs it.
  static func requireHerdr(_ command: String) throws {
    guard HerdrSocket.isAvailable else {
      throw SpaceStore.Failure(description: "\(command) runs its agent in Herdr, and Herdr is not running")
    }
  }

  /// Focuses the terminal of a Herdr reply opening one, a failure only reported.
  private static func focus(_ reply: String, herdr: LiveHerdr) {
    guard let terminal = SpaceRun.terminal(inReply: reply) else {
      return
    }
    do {
      try herdr.focus(terminal: terminal)
    } catch {
      printError("Could not focus \(terminal): \(error)")
    }
  }

  /// Returns the space to run in a directory and the directory through it: `$__SPACE_PATH` when set, else the one space
  /// holding it (a `root: ~` space not counting), else, asked, a new space started with its repository (named after
  /// it by default), a space its repository is added to as a worktree, the directory then taken in that worktree, or
  /// `catchall`.
  static func spaceTarget(of directory: String, settings: SpacesSettings, prompter: Prompter) throws -> (Space, String)
  {
    let store = SpaceStore(root: settings.root)
    if let path = ProcessInfo.processInfo.environment["__SPACE_PATH"], !path.isEmpty {
      return (store.load(path), directory)
    }
    let holding = store.which(directory, homeRoot: false)
    if holding.count == 1 {
      return (holding[0].space, directory)
    }
    let root = (try? Shell.run("git", ["-C", directory, "rev-parse", "--show-toplevel"]))
      .map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
      .flatMap { $0.isEmpty ? nil : $0 }
    let choices = SpaceRun.homelessChoices(inRepository: root != nil)
    let choice = choices[
      try prompter.pickOne("\(Paths.abbreviate(directory)) is in no space", items: choices.map(\.label))]
    guard let root, choice != .catchall else {
      return (try store.ensureCatchall(), directory)
    }
    let request = try Arguments(["--repository", root], valued: ["repository"])
    let repositories = try requestedRepositories(request, settings: settings, prompter: prompter)
    let actions = trackedActions(settings: settings, prompter: prompter)
    let before: Set<String>
    let space: Space
    if choice == .newSpace {
      let name = (root as NSString).lastPathComponent
      let typed = SpaceName.typed(try prompter.text("Space name", initial: name))
      before = []
      space = try actions.create(typed: typed, repositories: repositories, type: nil)
      printError("Started the space \(space.displayName) with \(name)")
    } else {
      let spaces = store.list()
      let picked = spaces[try prompter.pickOne("Add to", items: spaces.map(\.directory))]
      before = Set(picked.config.repositories.map(\.path))
      space = try actions.add(to: picked, repositories: repositories, type: nil)
    }
    guard let worktree = space.config.repositories.first(where: { !before.contains($0.path) }) else {
      return (space, space.path)
    }
    let (directoryPath, rootPath) = (SpaceStore.normalize(directory), SpaceStore.normalize(root))
    let inside = directoryPath.hasPrefix(rootPath + "/") ? String(directoryPath.dropFirst(rootPath.count)) : ""
    return (space, space.path + "/" + worktree.path + inside)
  }

  /// Picks a space, filtered by `query` and taken directly when it leaves one, else started from a local repository (see
  /// `SpaceRun.spaceChoices`), then a directory of it, then an agent or zsh (`SpaceRun.agent(for:...)` when set). Returns
  /// the directory and the command, empty for zsh.
  private static func pickRun(
    query: String, settings: SpacesSettings, prompter: Prompter, agent: String?, dotfilesAgent: String?
  ) throws -> (String, [String]) {
    let choices = SpaceRun.spaceChoices(SpaceStore(root: settings.root).list(), query: query) {
      SpaceStatus.label(of: $0, status: .of($0, settings: settings))
    }
    let picked =
      !query.isEmpty && choices.spaces.count == 1
      ? choices.spaces[0] : choices.spaces[try prompter.pickOne("Space", items: choices.labels)]
    let space = try picked ?? startFromRepository(query: query, settings: settings, prompter: prompter)
    let directories = SpaceRun.directories(of: space)
    let directory =
      directories.count == 1
      ? directories[0]
      : directories[
        try prompter.pickOne(
          "Directory of \(space.displayName)", items: directories.map(\.label),
          preselected: SpaceRun.preselected(directories, query: query))]
    let tool =
      try SpaceRun.agent(for: space, preferred: agent, dotfilesPreferred: dotfilesAgent)
      ?? SpaceRun.tools[try prompter.pickOne("Run in \(directory.label)", items: SpaceRun.tools)]
    return (directory.path, tool == "zsh" ? [] : [tool])
  }

  /// Picks a local clone, those matching `query` when some do, asks the name of a new space, the repository's by default, and
  /// creates the space with a worktree of it.
  private static func startFromRepository(query: String, settings: SpacesSettings, prompter: Prompter) throws -> Space {
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    let matching = clones.filter { FuzzyMatcher.matches($0.name, query: query) }
    let offered = query.isEmpty || matching.isEmpty ? clones : matching
    guard !offered.isEmpty else {
      throw SpaceStore.Failure(description: "No repository in \(settings.checkouts)")
    }
    let repository = offered[try prompter.pickOne("Repository of the new space", items: offered.map(\.name))]
    let typed = SpaceName.typed(try prompter.text("Space name", initial: SpaceRun.spaceName(for: repository)))
    let request = try Arguments(["--repository", repository.path], valued: ["repository"])
    let repositories = try requestedRepositories(request, settings: settings, prompter: prompter)
    let actions = trackedActions(settings: settings, prompter: prompter)
    let space = try actions.create(typed: typed, repositories: repositories, type: nil)
    printError("Started the space \(space.displayName) with \(repository.name)")
    return space
  }

  private static func absolute(_ path: String, in cwd: String) -> String {
    let expanded = Paths.expand(path)
    let full = expanded.hasPrefix("/") ? expanded : cwd + "/" + expanded
    return URL(fileURLWithPath: full).standardized.path
  }

  private static func isDirectory(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
  }
}
