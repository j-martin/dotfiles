import Foundation

/// `space run`, `space target` and `space open`: running programs in the Herdr space of a space (what `hrun` uses).
extension SpaceCLI {
  /// Runs `space run [--command] [--] [folder] [command...]`: see `SpaceRun.request`, `--command` telling a single word
  /// is a command the shell knows, e.g. an alias. Opens a terminal running the command (a shell without) in a new tab
  /// of the Herdr space of the folder's space, with a shell pane below it when there is a command. When this terminal
  /// is already in that Herdr space and running here is picked, prints the folder then the command, for the shell to
  /// `cd` and run, since a program cannot change its shell's folder.
  static func runInSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let environment = ProcessInfo.processInfo.environment
    let store = SpaceStore(root: settings.root)
    let cwd = environment["PWD"] ?? FileManager.default.currentDirectoryPath
    let request = try SpaceRun.request(
      arguments.positionals,
      exists: { FileManager.default.fileExists(atPath: absolute($0, in: cwd)) },
      isFolder: { isDirectory(absolute($0, in: cwd)) },
      isCommand: { arguments.flag("command") || Shell.which($0) != nil })
    var folder = cwd
    var command: [String] = []
    switch request {
    case .pick(let query):
      (folder, command) = try pickRun(
        query: query, settings: settings, prompter: prompter, agent: environment["AGENT"])
    case .run(let given, let rest):
      folder = given.map { absolute($0, in: cwd) } ?? cwd
      command = rest
    }
    let (space, target) = try spaceTarget(of: folder, settings: settings, prompter: prompter)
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
      space, folder: target, argv: SpaceRun.program(command: command, shell: shell), tabName: nil, window: window)
    if !command.isEmpty, let terminal = SpaceRun.terminal(inReply: reply) {
      try herdr.splitShellBelow(terminal, shell: shell)
    }
    return 0
  }

  /// Runs `space target [folder]`: prints the space folder and the folder to run in, tab separated, see
  /// `spaceTarget`.
  static func printTarget(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let cwd = ProcessInfo.processInfo.environment["PWD"] ?? FileManager.default.currentDirectoryPath
    let folder = arguments.positionals.first.map { absolute($0, in: cwd) } ?? cwd
    let (space, target) = try spaceTarget(of: folder, settings: settings, prompter: prompter)
    print(space.path + "\t" + target)
    return 0
  }

  /// Runs `space open <space> <folder> [--] [argv...]`: opens a terminal in the folder running `argv` (a shell
  /// without) in the Herdr space of the space (a new tab named `$__AGENT_TAB_NAME` when set), see `LiveHerdr.open`,
  /// and prints Herdr's reply.
  static func openInHerdr(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    guard arguments.positionals.count >= 2 else {
      throw SpaceStore.Failure(description: "space open needs a space and a folder")
    }
    let store = SpaceStore(root: settings.root)
    guard let space = store.find(arguments.positionals[0]) else {
      throw SpaceStore.Failure(description: "No space \(arguments.positionals[0])")
    }
    let reply = try LiveHerdr().open(
      space, folder: arguments.positionals[1], argv: Array(arguments.positionals.dropFirst(2)),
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
  /// words (`SpaceScratch.title`), creates `scratch <title>` without repos, the time naming it when the title is
  /// empty, then opens a tab of its Herdr space starting an agent on the prompt (`SpaceScratch.program`), and prints its
  /// folder. What the clipboard picker's scratch agent runs.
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
    let space = try trackedActions(settings: settings, prompter: prompter).create(typed: "scratch " + title, repos: [])
    _ = try LiveHerdr().open(
      space, folder: space.path, argv: SpaceScratch.program(prompt: prompt), tabName: nil, window: nil)
    print(space.path)
    return 0
  }

  /// Runs `space intake [--details <text>] [--dry-run] [input...]` (`space from` before): opens a tab named `intake`
  /// in the Herdr space of the `intake` space, in a new folder of it (`SpaceIntake.folder`), running Claude on the
  /// brief of the request (`SpaceIntake.brief`), and focuses it; see `intakeRequest` for what it asks. `--dry-run`
  /// prints the brief instead.
  static func intake(_ arguments: Arguments, settings: SpacesSettings, program: String, prompter: Prompter) throws
    -> Int32
  {
    let (input, details) = try intakeRequest(arguments, prompter: prompter)
    let brief = SpaceIntake.brief(input: input, details: details, command: program)
    if arguments.flag("dry-run") {
      print(brief)
      return 0
    }
    try requireHerdr("space intake")
    let store = SpaceStore(root: settings.root)
    let space = try store.ensureUndated(
      SpaceIntake.space, text: "# The intake agents (`space intake`), each in its own folder.\n")
    let folder = space.path + "/" + SpaceIntake.folder(input: input, date: Date())
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let herdr = LiveHerdr()
    let reply = try herdr.open(
      space, folder: folder, argv: SpaceIntake.program(brief: brief), tabName: SpaceIntake.tabName, window: nil)
    focus(reply, herdr: herdr)
    printError("Started the intake agent in \(Paths.abbreviate(folder))")
    return 0
  }

  /// Returns the request of `space intake` and its details: without a request, it is asked first (unless
  /// `--dry-run`), a blank answer starting nothing; nailgun's UI (`--prompts json`) is asked for the details, empty for
  /// none, unless given.
  static func intakeRequest(_ arguments: Arguments, prompter: Prompter) throws -> (input: String, details: String?) {
    var input = arguments.positionals.joined(separator: " ")
    if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !arguments.flag("dry-run") {
      input = try prompter.text("Request: a Slack URL, a URL or text", initial: "")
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

  /// Runs `space handoff [space] [--space <space>] [--close-caller] [--dry-run]`: opens a tab in the Herdr space of the
  /// space (the current one by default) running Claude at its root on `SpaceIntake.handoffPrompt`, focuses it, and
  /// prints the space's path; `--close-caller` then ends this Herdr terminal (`$HC_TERMINAL_ID`), e.g. the `intake`
  /// agent's. `--dry-run` prints the space, the folder and the program instead.
  static func handoff(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let space: Space
    if let given = arguments.positionals.first {
      guard let found = store.find(given) else {
        throw SpaceStore.Failure(description: "No space \(given) in \(settings.root)")
      }
      space = found
    } else {
      space = try currentSpace(arguments, settings: settings, prompter: prompter)
    }
    let argv = SpaceIntake.handoffProgram()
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
    let reply = try herdr.open(space, folder: space.root, argv: argv, tabName: nil, window: nil)
    focus(reply, herdr: herdr)
    printError("Handed off to an agent in \(space.displayName)")
    print(space.path)
    guard arguments.flag("close-caller"), let caller else {
      return 0
    }
    fflush(stdout)
    try HcSocket.kill(caller)
    try? HcSocket.remove(caller)
    return 0
  }

  /// Throws unless Herdr's app socket is there, `command` naming what needs it.
  private static func requireHerdr(_ command: String) throws {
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

  /// Returns the space to run in a folder and the folder through it: `$__SPACE_PATH` when set, else the one space
  /// holding it (a `root: ~` space not counting), else, asked, `catchall` or a space its repo is added to as a worktree,
  /// the folder then taken in that worktree.
  static func spaceTarget(of folder: String, settings: SpacesSettings, prompter: Prompter) throws -> (Space, String) {
    let store = SpaceStore(root: settings.root)
    if let path = ProcessInfo.processInfo.environment["__SPACE_PATH"], !path.isEmpty {
      return (store.load(path), folder)
    }
    let holding = store.which(folder, homeRoot: false)
    if holding.count == 1 {
      return (holding[0].space, folder)
    }
    let choice = try prompter.pickOne(
      "\(Paths.abbreviate(folder)) is in no space", items: ["Run in catchall", "Add its repo to a space"])
    if choice == 0 {
      return (try store.ensureCatchall(), folder)
    }
    guard
      let root = (try? Shell.run("git", ["-C", folder, "rev-parse", "--show-toplevel"]))
        .map({ String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }),
      !root.isEmpty
    else {
      throw SpaceStore.Failure(description: "\(folder) is not in a repo")
    }
    let spaces = store.list()
    let picked = spaces[try prompter.pickOne("Add to", items: spaces.map(\.folder))]
    let request = try Arguments(["--repo", root], valued: ["repo"])
    let selection = try requestedRepos(request, settings: settings, prompter: prompter)
    let added = try trackedActions(settings: settings, prompter: prompter).add(
      to: picked, repos: selection.requests, type: nil)
    let before = Set(picked.config.repos.map(\.path))
    guard let worktree = added.config.repos.first(where: { !before.contains($0.path) }) else {
      return (added, added.path)
    }
    let (folderPath, rootPath) = (SpaceStore.normalize(folder), SpaceStore.normalize(root))
    let inside = folderPath.hasPrefix(rootPath + "/") ? String(folderPath.dropFirst(rootPath.count)) : ""
    return (added, added.path + "/" + worktree.path + inside)
  }

  /// Picks a space, filtered by `query` and taken directly when it leaves one, else started from a local repo (see
  /// `SpaceRun.spaceChoices`), then a folder of it, then an agent or zsh (`agent` when set). Returns the folder and the
  /// command, empty for zsh.
  private static func pickRun(query: String, settings: SpacesSettings, prompter: Prompter, agent: String?) throws
    -> (String, [String])
  {
    let choices = SpaceRun.spaceChoices(SpaceStore(root: settings.root).list(), query: query) {
      SpaceStatus.label(of: $0, status: .of($0, settings: settings))
    }
    let picked =
      !query.isEmpty && choices.spaces.count == 1
      ? choices.spaces[0] : choices.spaces[try prompter.pickOne("Space", items: choices.labels)]
    let space = try picked ?? startFromRepo(query: query, settings: settings, prompter: prompter)
    let folders = SpaceRun.folders(of: space)
    let folder =
      folders.count == 1
      ? folders[0]
      : folders[
        try prompter.pickOne(
          "Folder of \(space.displayName)", items: folders.map(\.label),
          preselected: SpaceRun.preselected(folders, query: query))]
    var tool = agent ?? ""
    if tool.isEmpty {
      tool = SpaceRun.tools[try prompter.pickOne("Run in \(folder.label)", items: SpaceRun.tools)]
    }
    return (folder.path, tool == "zsh" ? [] : [tool])
  }

  /// Picks a local clone, those matching `query` when some do, asks the name of a new space, the repo's by default, and
  /// creates the space with a worktree of it.
  private static func startFromRepo(query: String, settings: SpacesSettings, prompter: Prompter) throws -> Space {
    let clones = LocalRepos.list(checkouts: settings.checkouts)
    let matching = clones.filter { FuzzyMatcher.matches($0.name, query: query) }
    let offered = query.isEmpty || matching.isEmpty ? clones : matching
    guard !offered.isEmpty else {
      throw SpaceStore.Failure(description: "No repo in \(settings.checkouts)")
    }
    let repo = offered[try prompter.pickOne("Repo of the new space", items: offered.map(\.name))]
    let typed = SpaceName.typed(try prompter.text("Space name", initial: SpaceRun.spaceName(for: repo)))
    let request = try Arguments(["--repo", repo.path], valued: ["repo"])
    let selection = try requestedRepos(request, settings: settings, prompter: prompter)
    let actions = trackedActions(settings: settings, prompter: prompter)
    let space = try actions.create(typed: typed, repos: selection.requests, type: nil)
    try actions.record(groups: selection.groups, in: space)
    printError("Started the space \(space.displayName) with \(repo.name)")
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
