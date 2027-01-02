import Foundation

/// The `space` commands shared by `nailgun-core` and `nailgun space`, so arguments and flags are identical.
public enum SpaceCLI {
  /// The version `nailgun` compares with a box's `nailgun-core`.
  public static let version = "0.1.0"

  /// Returns the usage text of `program`, e.g. `nailgun-core` or `nailgun space`.
  /// The options of every command that take a value; any other `--option` is a flag, e.g. `rm --pick`.
  static let valuedOptions: Set<String> = [
    "repository", "type", "space", "title", "select", "note", "to", "review", "root", "from",
    "tab", "name", "terminal", "return-to", "origin", "details", "until", "agent", "pick-pr", "scope",
  ]

  /// Returns the usage text of `program`, e.g. `nailgun-core` or `nailgun space`.
  public static func usage(program: String) -> String {
    return commandTree.renderUsage(for: [], program: program) ?? ""
  }

  /// Runs the command in `arguments` with `prompter` and returns the exit code. Messages go to stderr; paths and
  /// listings to stdout.
  public static func run(_ arguments: [String], program: String, prompter: Prompter = TerminalPrompter()) -> Int32 {
    var arguments = OutputFormat.extractOrExit(arguments)
    var prompter = prompter
    if let index = arguments.firstIndex(of: "--prompts"), index + 1 < arguments.count {
      if arguments[index + 1] == "json" {
        prompter = JSONPrompter()
      }
      arguments.removeSubrange(index...(index + 1))
    }
    arguments = commandTree.expand(arguments)
    if let path = commandTree.helpPath(arguments) {
      guard let text = commandTree.renderUsage(for: path, program: program) else {
        printError("No command \(path.joined(separator: " "))\n\n" + usage(program: program))
        return 2
      }
      print(text)
      return 0
    }
    let settings = SpacesSettings.load { path, error in
      printError("Could not read \(path): \(error)")
    }
    let command = arguments.first
    let rest = Array(arguments.dropFirst())
    do {
      if command == "history" {
        return try history(rest, settings: settings)
      }
      if command == "repositories", rest.first == "git" {
        return try gitEach(Array(rest.dropFirst()), settings: settings)
      }
      switch command {
      case "create":
        return try dispatchCreate(rest, settings: settings, program: program, prompter: prompter)
      case "repositories":
        return try dispatchRepositories(rest, settings: settings, prompter: prompter)
      case "prs":
        return try dispatchPullRequests(rest, settings: settings, prompter: prompter)
      case "tasks":
        return try dispatchTasks(rest, settings: settings, prompter: prompter)
      case "contexts":
        return try dispatchContexts(rest, settings: settings, prompter: prompter)
      case "agents":
        return try dispatchAgents(rest, settings: settings, prompter: prompter)
      case "herdr":
        return try dispatchHerdr(rest, settings: settings, prompter: prompter)
      case "notes":
        return try dispatchNotes(rest, prompter: prompter)
      case "version", "--version":
        print(version)
        return 0
      default:
        let parsed = try parseArguments(rest)
        return try dispatchRoot(command, parsed, settings: settings, program: program, prompter: prompter)
      }
    } catch let cancelled as PromptCancelled {
      printError("\(cancelled)")
      return 1
    } catch {
      printError("\(error)")
      return 1
    }
  }

  static func parseArguments(_ arguments: [String]) throws -> Arguments {
    let parsed = try Arguments(arguments, valued: valuedOptions, short: ["a": "all", "o": "open"])
    if parsed.flag("symlink") {
      throw SpaceStore.Failure(description: "--symlink is no longer supported: spaces always use worktrees")
    }
    return parsed
  }

  private static func dispatchRoot(
    _ command: String?, _ parsed: Arguments, settings: SpacesSettings, program: String, prompter: Prompter
  ) throws -> Int32 {
    switch command {
    case "list":
      return list(parsed, settings: settings)
    case "which":
      return which(parsed, settings: settings)
    case "sync" where parsed.flag("all"):
      return syncAll(settings: settings, prompter: prompter)
    case "status":
      return try status(parsed, settings: settings, prompter: prompter)
    case "prune":
      return try prune(parsed, settings: settings, prompter: prompter)
    case "sync":
      let space = try currentSpace(parsed, settings: settings, prompter: prompter)
      let store = SpaceStore(root: settings.root)
      var synced =
        parsed.flag("local")
        ? try SpaceSync(settings: settings).syncLocal(space, store: store)
        : try networkSync(settings: settings, prompter: prompter).sync(space, store: store)
      synced = recordSessions([synced], store: store).first ?? synced
      restorePaneless(in: [synced])
      if !parsed.flag("local"), let name = SpaceRename.proposal(for: synced),
        try prompter.confirm("Rename \(synced.displayName) after its ticket's title, as \(name)?", default: true)
      {
        let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
        synced = try SpaceRename(actions: actions, terminals: HerdrTerminals()).rename(synced, to: name) ?? synced
      }
      followHerdrNames(of: [synced])
      SpacesHistory(root: store.root, report: printError).commit("sync \(synced.displayName)")
      print(synced.path)
      return 0
    case "rename":
      return try rename(parsed, settings: settings, prompter: prompter)
    case "delete":
      return try remove(parsed, settings: settings, prompter: prompter)
    case "restore":
      return try restore(parsed, settings: settings, prompter: prompter)
    case "browse":
      return try browse(parsed, settings: settings, prompter: prompter)
    case "pick":
      return try pick(
        parsed, prompter: prompter is TerminalPrompter ? TerminalPrompter(allowPipedInput: true) : prompter)
    case "snooze":
      return try snooze(parsed, settings: settings, prompter: prompter)
    case "wake":
      return try wake(parsed, settings: settings, prompter: prompter)
    case "changes":
      return try changes(parsed, settings: settings, prompter: prompter)
    case "cd":
      return try cd(parsed, settings: settings, prompter: prompter)
    default:
      printError(usage(program: program))
      return 2
    }
  }

  private static func dispatchCreate(
    _ arguments: [String], settings: SpacesSettings, program: String, prompter: Prompter
  ) throws -> Int32 {
    switch arguments.first {
    case "review":
      let parsed = try parseArguments(Array(arguments.dropFirst()))
      guard let url = parsed.positionals.first else {
        throw SpaceStore.Failure(description: "space create review needs a PR URL")
      }
      return try review(
        url, settings: settings, prompter: prompter, populateOnly: parsed.flag("populate"),
        picked: parsed.flag("no-pick") ? [] : parsed.values("pick-pr").isEmpty ? nil : parsed.values("pick-pr"))
    case "scratch":
      return try scratch(try parseArguments(Array(arguments.dropFirst())), settings: settings, prompter: prompter)
    case "intake":
      return try intake(
        try parseArguments(Array(arguments.dropFirst())), settings: settings, program: program, prompter: prompter)
    case "undated":
      let parsed = try parseArguments(Array(arguments.dropFirst()))
      guard let name = parsed.positionals.first else {
        throw SpaceStore.Failure(description: "space create undated needs a name")
      }
      print(try SpaceStore(root: settings.root).ensureUndated(name, root: parsed.value("root")).path)
      return 0
    default:
      let parsed = try parseArguments(arguments)
      if let url = parsed.value("review") {
        return try review(url, settings: settings, prompter: prompter)
      }
      return try create(parsed, settings: settings, prompter: prompter)
    }
  }

  private static func dispatchRepositories(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(
        description: "usage: space repositories <add|list|move|clone|current|branch|worktree|git>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "add": return try add(parsed, settings: settings, prompter: prompter)
    case "list": return try repositories(parsed)
    case "move": return try move(parsed, settings: settings, prompter: prompter)
    case "clone": return try clone(parsed, settings: settings)
    case "current": return try repository(settings: settings, prompter: prompter)
    case "branch": return try branch(parsed, settings: settings, prompter: prompter)
    case "worktree": return try worktree(parsed, settings: settings, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown repositories command: \(subcommand)")
    }
  }

  private static func dispatchPullRequests(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(description: "usage: space prs <add|checkout|merge>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "add": return try addPullRequest(parsed, settings: settings, prompter: prompter)
    case "checkout":
      guard let url = parsed.positionals.first else {
        throw SpaceStore.Failure(description: "usage: space prs checkout <url> [--space <space>] [--new]")
      }
      return try checkOut(url, parsed, settings: settings, prompter: prompter)
    case "merge": return try merge(parsed, settings: settings, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown prs command: \(subcommand)")
    }
  }

  private static func dispatchTasks(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(description: "usage: space tasks <add|transition|current>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "add": return try addTasks(parsed, settings: settings, prompter: prompter)
    case "transition": return try transition(parsed, settings: settings, prompter: prompter)
    case "current": return ticket(parsed, settings: settings)
    default:
      throw SpaceStore.Failure(description: "Unknown tasks command: \(subcommand)")
    }
  }

  private static func dispatchContexts(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(description: "usage: space contexts <add>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "add": return try addContext(parsed, settings: settings, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown contexts command: \(subcommand)")
    }
  }

  private static func dispatchAgents(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(
        description: "usage: space agents <start|send|prompts|handoff|title|sessions|subagents|resume>")
    }
    if subcommand == "prompts" {
      return try dispatchPrompts(Array(arguments.dropFirst()), settings: settings, prompter: prompter)
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "start": return try agent(parsed, settings: settings, prompter: prompter)
    case "send": return try send(parsed, settings: settings, prompter: prompter)
    case "handoff": return try handoff(parsed, settings: settings, prompter: prompter)
    case "title": return try title(parsed)
    case "sessions": return try sessions(parsed, settings: settings, prompter: prompter)
    case "subagents": return try subagents(parsed)
    case "resume": return try resume(parsed, settings: settings, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown agents command: \(subcommand)")
    }
  }

  private static func dispatchHerdr(
    _ arguments: [String], settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(
        description: "usage: space herdr <show|open|close|run|arrange|plan|layout|pane|adopt|label|target>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "show": return try show(parsed, settings: settings, prompter: prompter)
    case "open": return try openInHerdr(parsed, settings: settings, prompter: prompter)
    case "close": return try close(parsed, settings: settings, prompter: prompter)
    case "run": return try runInSpace(parsed, settings: settings, prompter: prompter)
    case "arrange": return try arrange(parsed, settings: settings, prompter: prompter)
    case "plan": return try plan(parsed, settings: settings)
    case "layout": return try layout(parsed, settings: settings)
    case "put-back":
      restorePaneless(in: SpaceStore(root: settings.root).list())
      return 0
    case "pane": return try pane(parsed, settings: settings)
    case "adopt": return try adopt(parsed, settings: settings)
    case "label": return label(parsed, settings: settings)
    case "target": return try printTarget(parsed, settings: settings, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown herdr command: \(subcommand)")
    }
  }

  private static func dispatchNotes(_ arguments: [String], prompter: Prompter) throws -> Int32 {
    guard let subcommand = arguments.first else {
      throw SpaceStore.Failure(description: "usage: space notes <set|delete>")
    }
    let parsed = try parseArguments(Array(arguments.dropFirst()))
    switch subcommand {
    case "set": return try noteSet(parsed)
    case "delete": return try noteDelete(parsed, prompter: prompter)
    default:
      throw SpaceStore.Failure(description: "Unknown notes command: \(subcommand)")
    }
  }

  private static func plan(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let herdr = LiveHerdr()
    let plan = SpacePlan.make(
      layout: try herdr.layout(), facts: try herdr.facts(spaces: store.list().map(\.path)), store: store)
    let catchall = store.root + "/" + SpaceName.catchall
    if plan.moves.contains(where: { $0.to.path == catchall }) {
      try store.ensureCatchall()
    }
    if arguments.flag("json") {
      printJSON(plan)
      return 0
    }
    for move in plan.moves {
      print("\(move.terminals.joined(separator: " ")) (\(move.from.tabName)) -> \(move.to.name)")
    }
    for item in plan.ambiguous {
      print("\(item.terminal) (\(item.from.tabName)): several spaces, " + item.candidates.joined(separator: ", "))
    }
    for suggestion in plan.suggestions {
      print(
        "catchall terminals in \(Paths.abbreviate(suggestion.repository)): "
          + suggestion.terminals.joined(separator: " "))
    }
    return 0
  }

  /// Creates the review space of a PR. In a Herdr terminal the other PRs of its tickets are picked here, then it is
  /// filled in a background `hc` terminal labeled with the space, which notes in this one when done; `populateOnly`
  /// is that filling, unattended, checking out the PRs `picked` (`--pick-pr`, `--no-pick`).
  private static func review(
    _ url: String, settings: SpacesSettings, prompter: Prompter, populateOnly: Bool = false,
    picked: [String]? = nil
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "A review space needs a GitHub token")
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let review = SpaceReview(
      actions: actions, pullRequests: GitHubPullRequests(api: api),
      contexts: SpaceContextFinder(actions: actions, interactive: !populateOnly, trustHost: trustPrivateSource),
      interactive: !populateOnly, picked: picked)
    if populateOnly {
      print(try review.populate(url: url).path)
      return 0
    }
    if let existing = review.existing(url: url) {
      print(existing.path)
      return 0
    }
    let background = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] != nil && HcSocket.isAvailable
    guard let space = try review.create(url: url, populate: !background) else {
      return 1
    }
    if background, let reference = SpaceReview.reference(url) {
      let name = SpaceReview.terminalName(reference)
      let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
      let others = try review.pickOtherPullRequests(url: url)
      do {
        try HcSocket.run(
          [program, "space", "create", "review", url, "--populate"] + SpaceReview.pickArguments(others),
          cwd: space.path, name: name, labels: ["jm.space": space.path])
        printError("Filling \(space.directory) in the background: hc read \(name)")
      } catch {
        printError("Could not fill it in the background (\(error)), filling it here")
        var here = review
        here.picked = others
        _ = try here.populate(url: url)
      }
    }
    print(space.path)
    return 0
  }

  static func create(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    var typed = arguments.positionals.joined(separator: " ")
    let checkout = try checkoutToCreateFrom(arguments, typed: typed, settings: settings, prompter: prompter)
    let current = checkout == nil ? currentRepository(arguments, settings: settings) : nil
    if typed.isEmpty, let checkout {
      typed = try prompter.text(
        "Space name or ticket", initial: SpaceFromCheckout.suggestedName(branch: checkout.branch))
    } else if typed.isEmpty {
      let initial = current.map { String($0.name.split(separator: "/").last ?? "") } ?? ""
      typed = try prompter.text("Space name, ticket or PR URL", initial: initial)
    }
    typed = SpaceName.typed(typed)
    let actions = trackedActions(settings: settings, prompter: prompter)
    if let checkout {
      let agent = agentToStart(arguments)
      let space = try actions.create(typed: typed, from: checkout, type: arguments.value("type"))
      return try created(space, arguments, actions: actions, agent: agent)
    }
    if SpaceReview.reference(typed) != nil {
      return try createFromPullRequest(typed, arguments, actions: actions, settings: settings, prompter: prompter)
    }
    if arguments.flag("pick-child"), arguments.positionals.count == 1 {
      typed = try actions.pickEpicOrChild(typed)
    }
    let repositories = try requestedRepositories(arguments, settings: settings, prompter: prompter, current: current)
    let agent = agentToStart(arguments)
    let space = try actions.create(typed: typed, repositories: repositories, type: arguments.value("type"))
    return try created(space, arguments, actions: actions, agent: agent)
  }

  /// Returns whether `create` shows the space in Herdr: in a Herdr terminal or with `--show` (the Spaces menu's
  /// Create Space…), unless `--no-show`.
  private static func showsCreated(_ arguments: Arguments) -> Bool {
    let inHerdr = !(ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? "").isEmpty
    return (inHerdr || arguments.flag("show")) && !arguments.flag("no-show")
  }

  /// Returns the agent `created` starts once the space shows in Herdr (`$AGENT`, else OpenCode), without asking; nil
  /// with `--no-agent`, or when it does not show (see `showsCreated`).
  private static func agentToStart(_ arguments: Arguments) -> String? {
    guard showsCreated(arguments), !arguments.flag("no-agent") else {
      return nil
    }
    return SpaceRun.agent(preferred: ProcessInfo.processInfo.environment["AGENT"])
  }

  /// Prints the path of the space `create` made, its `--origin` recorded first (see `SpaceActions.record(origin:in:)`),
  /// then, when it shows (see `showsCreated`), shows its Herdr space,
  /// opened with a shell in its `start` directory (its only repository's, else its root), a failure only reported, and starts
  /// `agent` (see `agentToStart`) at its root in a new tab, focused.
  private static func created(_ space: Space, _ arguments: Arguments, actions: SpaceActions, agent: String?) throws
    -> Int32
  {
    if let origin = arguments.value("origin") {
      try actions.record(origin: origin, in: space)
    }
    print(space.path)
    guard showsCreated(arguments) else {
      return 0
    }
    do {
      try showInHerdr(space, directory: space.start, focus: false)
    } catch {
      printError("Could not show \(space.displayName) in Herdr: \(error)")
    }
    guard let tool = agent else {
      return 0
    }
    do {
      let herdr = LiveHerdr()
      let reply = try herdr.open(
        space, directory: space.root, argv: SpaceRun.agentProgram(tool: tool), tabName: nil, window: nil)
      if let terminal = SpaceRun.terminal(inReply: reply) {
        try herdr.focus(terminal: terminal)
      }
    } catch {
      printError("Could not start \(tool) in \(space.displayName): \(error)")
    }
    return 0
  }

  /// Returns the checkout `create` takes the repository and branch of: `--from`'s, the one picked among the clones on a
  /// branch with `--from-checkout`, else the current directory's when it is on a branch other than its default one and
  /// the answer to using it is yes; none with repositories given or a PR URL typed, or in the spaces directory.
  private static func checkoutToCreateFrom(
    _ arguments: Arguments, typed: String, settings: SpacesSettings, prompter: Prompter
  ) throws -> SpaceCheckout? {
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    if let from = arguments.value("from") {
      let directory = Paths.resolve(from, base: FileManager.default.currentDirectoryPath)
      guard let checkout = SpaceFromCheckout.checkout(at: directory, clones: clones) else {
        throw SpaceStore.Failure(description: "\(from) is not a checkout on a branch other than its default one")
      }
      return checkout
    }
    if arguments.flag("from-checkout") {
      let candidates = SpaceFromCheckout.candidates(clones)
      guard !candidates.isEmpty else {
        throw SpaceStore.Failure(description: "No clone in \(settings.checkouts) is on a branch other than its default")
      }
      let picked = try prompter.pickOne(
        "Checkout to create the space from", items: candidates.map { "\($0.repository.name) on \($0.branch)" })
      return candidates[picked]
    }
    let given = !arguments.values("repository").isEmpty || arguments.flag("no-repositories")
    guard !given, SpaceReview.reference(SpaceName.typed(typed)) == nil,
      let current = currentDirectoryOutsideSpaces(settings),
      let checkout = SpaceFromCheckout.checkout(at: current, clones: clones)
    else {
      return nil
    }
    let question =
      "Create it from \(checkout.repository.name) on \(checkout.branch), moving the branch to its worktree?"
    return try prompter.confirm(question, default: true) ? checkout : nil
  }

  /// Returns the current directory, nil when it is the spaces directory or in it.
  private static func currentDirectoryOutsideSpaces(_ settings: SpacesSettings) -> String? {
    let current = SpaceStore.normalize(FileManager.default.currentDirectoryPath)
    let root = SpaceStore.normalize(Paths.expand(settings.root))
    guard current != root, !current.hasPrefix(root + "/") else {
      return nil
    }
    return current
  }

  /// Returns the repository of the checkout `create` runs in, outside the spaces directory and the home directory (the
  /// dotfiles); nil with repositories given, or outside a checkout.
  private static func currentRepository(_ arguments: Arguments, settings: SpacesSettings) -> LocalRepository? {
    let given = !arguments.values("repository").isEmpty || arguments.flag("no-repositories")
    guard !given, let current = currentDirectoryOutsideSpaces(settings),
      let repository = SpaceFromCheckout.repository(
        at: current, clones: LocalRepositories.list(checkouts: settings.checkouts)),
      repository.path != SpaceStore.normalize(FileManager.default.homeDirectoryForCurrentUser.path)
    else {
      return nil
    }
    return repository
  }

  /// Creates the task space of the PR at `url` with it checked out, and the repositories of `--repository`
  /// only, printing its path.
  private static func createFromPullRequest(
    _ url: String, _ arguments: Arguments, actions: SpaceActions, settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "A space of a PR needs a GitHub token")
    }
    let repositories =
      arguments.values("repository").isEmpty
      ? [] : try requestedRepositories(arguments, settings: settings, prompter: prompter)
    let agent = agentToStart(arguments)
    let interactive = !(prompter is TerminalPrompter) || TerminalPrompter.isInteractive()
    let review = SpaceReview(
      actions: actions, pullRequests: GitHubPullRequests(api: api),
      contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
      interactive: interactive)
    guard
      let space = try review.createSpace(url: url, repositories: repositories, type: arguments.value("type"))
    else {
      return 1
    }
    return try created(space, arguments, actions: actions, agent: agent)
  }

  private static func add(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let present = Set(
      space.config.repositories.map { $0.repository.split(separator: "/").suffix(2).joined(separator: "/") })
    let repositories = try requestedRepositories(arguments, settings: settings, prompter: prompter, exclude: present)
    guard !repositories.isEmpty else {
      printError("No repository to add")
      return 1
    }
    let actions = trackedActions(settings: settings, prompter: prompter)
    let added = try actions.add(to: space, repositories: repositories, type: arguments.value("type"))
    guard arguments.flag("directories") else {
      print(added.path)
      return 0
    }
    let before = Set(space.config.repositories.map(\.path))
    for repository in added.config.repositories where !before.contains(repository.path) {
      print(added.path + "/" + repository.path)
    }
    return 0
  }

  /// Returns the repositories of `--repository` (even one `exclude` names, e.g. a second worktree of a repository), cloned when missing,
  /// else those picked (`current` marked first), but those `exclude` names; none with `--no-repositories`.
  static func requestedRepositories(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, exclude: Set<String> = [],
    current: LocalRepository? = nil
  ) throws -> [RepositoryRequest] {
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    var rows: [RepositoryPicker.Row] = []
    for reference in arguments.values("repository") {
      if let clone = LocalRepositories.resolve(reference, in: clones) {
        rows.append(RepositoryPicker.Row(repository: clone.name, source: "cloned", path: clone.path))
      } else if let target = GitClone.target(reference) {
        rows.append(RepositoryPicker.Row(repository: target.name, source: nil))
      } else {
        throw SpaceStore.Failure(description: "\(reference) names no repository")
      }
    }
    let explicit = !rows.isEmpty || arguments.flag("no-repositories")
    let picker = RepositoryPicker(
      settings: settings, prompter: prompter, report: printError,
      gitHubRepositories: explicit ? [] : gitHubRepositories(),
      saveFavorites: savePrivateFavorites)
    if explicit {
      return try picker.resolve(rows, clones: clones)
    }
    return try picker.pick(exclude: exclude, current: current)
  }

  /// Returns the cached GitHub repositories: fetched now when there is no cache yet, and refreshed in the background when it
  /// is older than a day.
  private static func gitHubRepositories() -> [String] {
    if let cache = GitHubRepositoryList.load() {
      if Date().timeIntervalSince(cache.updated) > 24 * 3600 {
        refreshInBackground()
      }
      return cache.repositories
    }
    guard GitHubClient.hasToken else {
      return []
    }
    printError("Fetching your GitHub repositories once, `space repositories list --refresh` fetches them again…")
    do {
      return try GitHubRepositoryList.refresh(try GitHubClient.api()).repositories
    } catch {
      printError("Could not list your GitHub repositories, showing the clones only: \(error)")
      return []
    }
  }

  /// Starts `<this program> space repositories list --refresh` without waiting for it.
  private static func refreshInBackground() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    process.arguments = ["space", "repositories", "list", "--refresh"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }

  /// Writes `favorites` to `spaces.favoriteRepositories` of the private settings.
  private static func savePrivateFavorites(_ favorites: [String]) throws {
    try SpacesSettingsFile.editPrivate { SpacesSettingsFile.setList("favoriteRepositories", to: favorites, in: $0) }
  }

  private static func trustPrivateSource(_ host: String) throws {
    try SpacesSettingsFile.editPrivate { SpacesSettingsFile.appendContextSource(host, to: $0) }
  }

  private static func repositories(_ arguments: Arguments) throws -> Int32 {
    let repositories =
      arguments.flag("refresh")
      ? try GitHubRepositoryList.refresh(try GitHubClient.api()).repositories : gitHubRepositories()
    if arguments.flag("json") {
      printJSON(repositories)
    } else {
      for repository in repositories {
        print(repository)
      }
    }
    return 0
  }

  private static func clone(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let targets = try arguments.positionals.map { reference -> GitClone.Target in
      guard let target = GitClone.target(reference) else {
        throw SpaceStore.Failure(description: "\(reference) names no repository; a bare name needs GITHUB_WORK_ORG")
      }
      return target
    }
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "clone needs a repository, e.g. `clone org/repository`")
    }
    let result = GitClone.clone(targets, checkouts: settings.checkouts)
    for target in targets {
      if let directory = result.directories[target.path] {
        print(directory)
      }
    }
    result.failures.forEach(printError)
    return result.failures.isEmpty ? 0 : 1
  }

  private static func addContext(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard arguments.positionals.count == 1 else {
      throw SpaceStore.Failure(
        description: "usage: space contexts add <url|directory> [--note <why>] [--space <space>]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addContext(arguments.positionals[0], note: arguments.value("note"), to: space)
    return 0
  }

  private static func addPullRequest(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Int32
  {
    guard arguments.positionals.count == 1 else {
      throw SpaceStore.Failure(description: "usage: space prs add <url> [--draft] [--space <space>]")
    }
    let url = arguments.positionals[0]
    guard
      let space = try currentSpace(
        arguments, settings: settings, prompter: prompter, offering: nil, pullRequest: url)
    else {
      throw SpaceStore.Failure(description: "No space picked")
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addPullRequest(url, state: arguments.flag("draft") ? "draft" : "open", to: space)
    return 0
  }

  /// Checks a PR out as a worktree of the current space, else the one picked, printing the space's path. The picker
  /// offers a new work space of the PR first (see `SpaceReview.createSpace`), which `--new` makes without asking.
  private static func checkOut(
    _ url: String, _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "Checking a PR out needs a GitHub token")
    }
    let newSpace = "New space for " + SpaceReview.label(url)
    let picked =
      arguments.flag("new")
      ? nil
      : try currentSpace(arguments, settings: settings, prompter: prompter, offering: newSpace, pullRequest: url)
    guard let space = picked else {
      let actions = trackedActions(settings: settings, prompter: prompter)
      let interactive = !(prompter is TerminalPrompter) || TerminalPrompter.isInteractive()
      let review = SpaceReview(
        actions: actions, pullRequests: GitHubPullRequests(api: api),
        contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
        interactive: interactive)
      guard let created = try review.createSpace(url: url) else {
        return 1
      }
      print(created.path)
      return 0
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    guard
      try SpaceReview(actions: actions, pullRequests: GitHubPullRequests(api: api)).checkOut(url: url, into: space)
        != nil
    else {
      return 1
    }
    print(space.path)
    return 0
  }

  private static func addTasks(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard !arguments.positionals.isEmpty else {
      throw SpaceStore.Failure(description: "usage: space tasks add <ticket>... [--space <space>] [--pick-child]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = trackedActions(settings: settings, prompter: prompter)
    var keys = arguments.positionals
    if arguments.flag("pick-child") {
      keys = try keys.map { try actions.pickEpicOrChild($0) }
    }
    try actions.record(tasks: keys, in: space)
    printError("Added \(keys.map(actions.link).joined(separator: ", ")) to \(space.directory)")
    print(space.path)
    return 0
  }

  /// Returns the actions of `create` and `add`, with the live trackers.
  static func trackedActions(settings: SpacesSettings, prompter: Prompter) -> SpaceActions {
    let tracking = SpaceTransitions(
      trackers: Trackers.live(defaultName: settings.defaultTracker), prompter: prompter, report: printError)
    return SpaceActions(settings: settings, prompter: prompter, report: printError, tracking: tracking)
  }

  private static func move(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let source = try currentSpace(arguments, settings: settings, prompter: prompter)
    let repositories = source.config.repositories
    guard !repositories.isEmpty else {
      throw SpaceStore.Failure(description: "\(source.directory) has no repository")
    }
    var paths = arguments.positionals
    if paths.isEmpty {
      let picked = try prompter.pick(
        "Repositories to move", items: repositories.map(\.path), multiple: true, preselected: [])
      paths = picked.map { repositories[$0].path }
    }
    guard !paths.isEmpty else {
      return 1
    }
    let store = SpaceStore(root: settings.root)
    let actions = trackedActions(settings: settings, prompter: prompter)
    let target: Space
    if let name = arguments.value("to") {
      target = try store.find(name) ?? actions.create(typed: name, repositories: [])
    } else {
      let others = store.list().filter { $0.path != source.path }
      let items = ["A new space…"] + others.map(\.directory)
      let picked = try prompter.pickOne("Move to", items: items, preselected: others.isEmpty ? 0 : 1)
      if picked == 0 {
        target = try actions.create(typed: try prompter.text("New space name or ticket", initial: ""), repositories: [])
      } else {
        target = others[picked - 1]
      }
    }
    guard let moved = try SpaceMove(actions: actions, terminals: HerdrTerminals()).move(paths, from: source, to: target)
    else {
      return 1
    }
    print(moved.path)
    return 0
  }

  /// Renames the current space, else the one picked, after the positionals, else the name asked (its ticket's title
  /// offered), its directory too with `--directory`, printing its path.
  private static func rename(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let directory = arguments.flag("directory")
    if arguments.flag("all") {
      return renameAll(settings: settings, prompter: prompter, directories: directory)
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    var name = arguments.positionals.joined(separator: " ")
    if name.isEmpty {
      name = try prompter.text(
        "New name of \(directory ? space.directory : space.displayName)", initial: SpaceRename.suggestion(for: space))
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    guard
      let renamed = try SpaceRename(actions: actions, terminals: HerdrTerminals()).rename(
        space, to: name, directory: directory)
    else {
      return 1
    }
    print(renamed.path)
    return 0
  }

  /// Renames every dated space after the name `rename` offers, their directories too with `directories`.
  private static func renameAll(settings: SpacesSettings, prompter: Prompter, directories: Bool) -> Int32 {
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    return SpaceRename(actions: actions, terminals: HerdrTerminals()).renameAll(directories: directories) ? 0 : 1
  }

  /// Arranges Herdr, asking what to do with each space without a Herdr space unless `--open-missing` opens them all,
  /// and with each stray terminal unless `--keep-strays` keeps them all.
  private static func arrange(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let caller = arguments.value("return-to") ?? ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? ""
    defer {
      if !caller.isEmpty, !arguments.flag("dry-run") {
        do {
          try LiveHerdr().focus(terminal: caller)
        } catch {
          printError("Could not go back to \(caller): \(error)")
        }
      }
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    var arrange = SpaceArrange(
      store: SpaceStore(root: settings.root), report: { print($0) },
      prompter: arguments.flag("open-missing") ? nil : prompter,
      remove: { space in
        try removeChecked(space, removal: removal, settings: settings, prompter: prompter)
      },
      resume: { space in
        let (recorded, sessions) = try lastSessions(of: space, settings: settings)
        if !sessions.isEmpty {
          try reopen(sessions, in: recorded, herdr: LiveHerdr())
        }
      }, strayPrompter: arguments.flag("keep-strays") ? nil : prompter)
    arrange.askMissing = arguments.flag("ask-missing")
    arrange.restore = { path in
      let directory = (path as NSString).lastPathComponent
      guard
        let archived = SpaceStore(root: settings.root).list(archived: true).first(where: { $0.directory == directory })
      else {
        return nil
      }
      return try removal.restore(archived)
    }
    try arrange.arrange(dryRun: arguments.flag("dry-run"), closeUnmanaged: arguments.flag("close-unmanaged"))
    return 0
  }

  static func remove(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let outside =
      arguments.positionals.isEmpty && arguments.value("space") == nil && !arguments.flag("done")
      && SpaceStore(root: settings.root).which(FileManager.default.currentDirectoryPath, homeRoot: false).isEmpty
    if arguments.flag("all") || outside {
      return try removePickedWithStatus(
        arguments, settings: settings, prompter: prompter, sync: !arguments.flag("force"))
    }
    var space: Space
    if arguments.flag("done") {
      let done = SpaceStatus.closable(SpaceStore(root: settings.root).list(), settings: settings)
      guard !done.isEmpty else {
        throw SpaceStore.Failure(
          description: "No space to close: none is done, empty, or ephemeral and stale")
      }
      space =
        done[
          try prompter.pickOne(
            "Remove the space to close",
            items: done.map { SpaceStatus.label(of: $0, status: .of($0, settings: settings)) })]
    } else {
      space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    }
    if !arguments.flag("force") {
      switch try checkedBeforeRemoval(space, settings: settings, prompter: prompter) {
      case .remove(let synced): space = synced
      case .merged(let status): return status
      case .aborted: return 1
      }
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    let keepTickets = arguments.flag("keep-tickets") || arguments.flag("force")
    guard try keepTickets || removal.askAboutOpenTickets(space) else {
      printError("Aborted: \(space.directory) is untouched")
      return 1
    }
    let tickets = TicketQuestions(leaveAll: true)
    guard let archived = try removal.remove(space, force: arguments.flag("force"), tickets: tickets) else {
      printError("Aborted: \(space.directory) is untouched past that point")
      return 1
    }
    print(archived)
    return 0
  }

  /// Runs `space history [git arguments...]`: git on the spaces' history (`SpacesHistory`), `log --stat` without
  /// arguments, attached to the terminal.
  private static func history(_ arguments: [String], settings: SpacesSettings) throws -> Int32 {
    let history = SpacesHistory(root: SpaceStore(root: settings.root).root, report: printError)
    try history.ensure()
    return try Shell.runAttached(
      "git", history.arguments(arguments.isEmpty ? ["log", "--stat"] : arguments), in: history.root)
  }

  /// What to do with a space about to be removed, see `checkedBeforeRemoval`.
  private enum RemovalCheck {
    /// Remove it, as synced.
    case remove(Space)
    /// Its open PRs were merged first (`space merge`, which offered to remove it), exiting with the status.
    case merged(Int32)
    case aborted
  }

  /// Checks `space` before any removal but a forced one: synced first, then, with PRs still open (closed and merged
  /// ones are fine), asks to merge them first (`space merge`), remove it anyway or abort; its tickets not done are asked
  /// about next (`SpaceRemoval.askAboutOpenTickets`).
  private static func checkedBeforeRemoval(_ given: Space, settings: SpacesSettings, prompter: Prompter) throws
    -> RemovalCheck
  {
    let space = syncedBeforeRemoval(given, settings: settings, prompter: prompter)
    guard let question = SpaceMerge.openQuestion(space) else {
      return .remove(space)
    }
    switch try prompter.pickOne(question, items: SpaceMerge.openChoices) {
    case 0: return .merged(try merge(space, settings: settings, prompter: prompter))
    case 1: return .remove(space)
    default:
      printError("Aborted: \(space.directory) is untouched")
      return .aborted
    }
  }

  /// Removes `space` once `checkedBeforeRemoval` allows it, returning its archive; nil when kept (aborted, or its PRs
  /// merged first, `space merge` having offered to remove it).
  static func removeChecked(_ space: Space, removal: SpaceRemoval, settings: SpacesSettings, prompter: Prompter)
    throws -> String?
  {
    guard case .remove(let synced) = try checkedBeforeRemoval(space, settings: settings, prompter: prompter),
      try removal.askAboutOpenTickets(synced)
    else {
      return nil
    }
    return try removal.remove(synced, tickets: TicketQuestions(leaveAll: true))
  }

  /// Returns `space` synced (its PRs and tickets as GitHub and the tracker have them now), so `rm` asks about the
  /// open PRs and tickets as they are; `space` as it was when the sync fails, reported.
  private static func syncedBeforeRemoval(_ space: Space, settings: SpacesSettings, prompter: Prompter) -> Space {
    do {
      return try networkSync(settings: settings, prompter: prompter, interactive: false).sync(
        space, store: SpaceStore(root: settings.root))
    } catch {
      printError("Could not sync \(space.displayName), going on with its last sync: \(error)")
      return space
    }
  }

  /// `space rm --pick`: removes the spaces picked among the dated ones, the closable ones preselected, once confirmed,
  /// each shown with `label` (its directory and mark by default); unless `--force`, a space with open PRs asks to merge
  /// them first, remove it anyway or keep it, see `SpaceMerge.askAboutOpen`.
  private static func removePicked(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, label: ((Space) -> String)? = nil
  ) throws -> Int32 {
    let offered = SpaceRemoval.offered(SpaceStore(root: settings.root).list(), settings: settings)
    guard !offered.spaces.isEmpty else {
      throw SpaceStore.Failure(description: "No space to remove")
    }
    var picked = try prompter.pick(
      "Spaces to remove (the done, empty and stale ephemeral ones picked)",
      items: offered.spaces.map { label?($0) ?? SpaceStatus.label(of: $0, status: .of($0, settings: settings)) },
      multiple: true,
      preselected: offered.preselected
    ).map { offered.spaces[$0] }
    guard !picked.isEmpty else {
      throw PromptCancelled("No space picked")
    }
    let list = picked.map { "  " + $0.directory }.joined(separator: "\n")
    guard try prompter.confirm("Remove these \(picked.count) space(s)?\n\(list)", default: false) else {
      printError("Aborted: no space removed")
      return 1
    }
    if !arguments.flag("force") {
      picked = try SpaceMerge.askAboutOpen(
        picked, prompter: prompter,
        merge: { _ = try merge($0, settings: settings, prompter: prompter) }, report: printError)
      guard !picked.isEmpty else {
        return 0
      }
    }
    let tickets = TicketQuestions(leaveAll: arguments.flag("keep-tickets"))
    if !tickets.leaveAll, !arguments.flag("force"), let question = TicketQuestions.upFrontQuestion(picked) {
      tickets.leaveAll = try prompter.pickOne(question, items: TicketQuestions.upFront) == 1
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    let removed = removal.remove(picked, force: arguments.flag("force"), tickets: tickets)
    for archived in removed.archived {
      print(archived)
    }
    guard removed.failed.isEmpty else {
      printError("Kept \(removed.failed.count) space(s): " + removed.failed.joined(separator: ", "))
      return 1
    }
    return 0
  }

  private static func restore(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let archived = SpaceStore(root: settings.root).list(archived: true)
    guard !archived.isEmpty else {
      throw SpaceStore.Failure(description: "No archived space")
    }
    let space: Space
    if let name = arguments.positionals.first {
      guard let found = archived.first(where: { $0.directory == name || SpaceName.undated($0.directory) == name })
      else {
        throw SpaceStore.Failure(description: "No archived space \(name)")
      }
      space = found
    } else {
      space = archived[try prompter.pickOne("Restore", items: archived.map(\.directory))]
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let restored = try SpaceRemoval(actions: actions, terminals: HerdrTerminals()).restore(space)
    print(restored.path)
    if !arguments.flag("no-show"), try showInHerdr(restored, directory: restored.start, focus: false) {
      offerResume(restored, settings: settings, prompter: prompter)
    }
    return 0
  }

  /// Returns the network sync of this machine: the trackers, and the PRs through GitHub when a token is found.
  /// Syncs every space unattended, the links of unknown sources left for the next interactive sync; one failing does
  /// not stop the others.
  private static func syncAll(settings: SpacesSettings, prompter: Prompter) -> Int32 {
    let store = SpaceStore(root: settings.root)
    let failures = syncEverySpace(store: store, settings: settings, prompter: prompter)
    for space in SpaceStatus.closable(store.list(), settings: settings) {
      print(space.path)
    }
    return failures.isEmpty ? 0 : 1
  }

  /// Runs `space status [--no-sync] [--json] [--remove]`, see the usage.
  private static func status(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let failures =
      arguments.flag("no-sync")
      ? [] : syncEverySpaceShowingProgress(store: store, settings: settings, prompter: prompter)
    let rows = statusRows(store: store, settings: settings)
    if arguments.flag("json") {
      printJSON(rows)
    } else if !(prompter is JSONPrompter) {
      for line in SpaceStatusReport.table(rows) {
        print(line)
      }
    }
    if arguments.flag("remove") {
      return try removePicked(arguments, settings: settings, prompter: prompter, label: statusLabels(rows))
    }
    return failures.isEmpty ? 0 : 1
  }

  /// Returns the `space status` row of each space of `store`.
  private static func statusRows(store: SpaceStore, settings: SpacesSettings) -> [SpaceStatusRow] {
    return store.list().map { space in
      let status = SpaceStatus.of(space, settings: settings)
      return SpaceStatusReport.row(space, status: status, closable: SpaceStatus.isClosable(space, status: status))
    }
  }

  /// Returns the label of a space in the removal picker: its `space status` row among `rows`, else its directory.
  private static func statusLabels(_ rows: [SpaceStatusRow]) -> (Space) -> String {
    let labels = Dictionary(rows.map { ($0.path, SpaceStatusReport.label($0)) }) { first, _ in first }
    return { labels[$0.path] ?? $0.directory }
  }

  /// `space rm --pick`, and `space rm` outside a space: syncs every space first when `sync`, its progress shown, then
  /// picks the spaces to remove, each labeled as `space status` shows it.
  private static func removePickedWithStatus(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, sync: Bool
  ) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    if sync {
      _ = syncEverySpaceShowingProgress(store: store, settings: settings, prompter: prompter)
    }
    return try removePicked(
      arguments, settings: settings, prompter: prompter,
      label: statusLabels(statusRows(store: store, settings: settings)))
  }

  /// Syncs every space of `store` (see `syncEverySpace`), at a terminal its progress on one line, erased once done, its
  /// failures kept; returns the failures.
  private static func syncEverySpaceShowingProgress(store: SpaceStore, settings: SpacesSettings, prompter: Prompter)
    -> [String]
  {
    let line = StatusLine.ofStandardError()
    statusLine.withLock { $0 = line }
    printError("Syncing every space…")
    let failures = syncEverySpace(store: store, settings: settings, prompter: prompter)
    statusLine.withLock { $0 = nil }
    line?.finish()
    if line != nil {
      failures.forEach(printError)
    }
    return failures
  }

  /// Syncs every space of `store` unattended, records their agent sessions and renames their Herdr spaces; returns
  /// why each that failed did, each reported.
  private static func syncEverySpace(store: SpaceStore, settings: SpacesSettings, prompter: Prompter) -> [String] {
    let sync = Concurrent.Shared(networkSync(settings: settings, prompter: prompter, interactive: false))
    let failed = Concurrent.Locked<[String]>([])
    _ = try? Concurrent.map(store.list(), workers: syncWorkers) { space in
      do {
        try sync.value.sync(space, store: store)
      } catch {
        let message = "Could not sync \(space.directory): \(error)"
        failed.withLock { $0.append(message) }
        printError(message)
      }
    }
    recordSessions(store.list(), store: store)
    restorePaneless(in: store.list())
    followHerdrNames(of: store.list())
    SpacesHistory(root: store.root, report: printError).commit("sync --all")
    return failed.withLock { $0 }
  }

  /// The status line the reports of a long run go to, one replacing the other, when set (`space status` syncing at a
  /// terminal); nil writes them as lines.
  static let statusLine = Concurrent.Locked<StatusLine?>(nil)

  /// Records the agent sessions of `spaces`, see `SpaceSessions.record`, a failure only reported; returns the spaces as
  /// written, as given on a failure.
  @discardableResult
  static func recordSessions(_ spaces: [Space], store: SpaceStore) -> [Space] {
    do {
      return try SpaceSessions.record(
        spaces, store: store, finder: AgentSessionFinder(), terminals: SpaceSessions.liveTerminals())
    } catch {
      printError("Could not record the agent sessions: \(error)")
      return spaces
    }
  }

  /// Puts back the running terminals of `spaces` that Herdr shows in no pane, see `PanelessTerminals.restore`, a
  /// failure only reported.
  private static func restorePaneless(in spaces: [Space]) {
    do {
      try PanelessTerminals.restore(in: spaces, report: printError)
    } catch {
      printError("Could not put back the terminals without a pane: \(error)")
    }
  }

  /// Renames the Herdr spaces of `spaces` after them, see `SpaceArrange.followNames`, a failure only reported.
  private static func followHerdrNames(of spaces: [Space]) {
    do {
      try SpaceArrange.followNames(of: spaces, report: printError)
    } catch {
      printError("Could not rename their Herdr spaces: \(error)")
    }
  }

  /// Spaces `sync --all` syncs at once, each sending up to `SpaceNetworkSync.workers` requests.
  static let syncWorkers = 4

  /// Removes the orphans of the spaces deleted without `space rm`, deletes the archives older than
  /// `spaces.archiveDays`, archives the intake directories idle for `spaces.ephemeralDays`, then prints the scratch spaces idle for `spaces.scratchIdleDays` (`scratch<tab><path>`) and
  /// the spaces whose PRs are all merged (`merged<tab><path>`), or with `--archive` asks which of them to remove, the
  /// merged ones offering Done for their tickets.
  private static func prune(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    SpaceOrphanRemoval(root: store.root, checkouts: settings.checkouts, report: printError).remove(spaces: store.list())
    let maintenance = SpaceMaintenance(store: store, terminals: HerdrTerminals())
    printError("Deleting the archives older than \(settings.archiveDays) days…")
    for space in try maintenance.prune(days: settings.archiveDays) {
      printError("Deleted the archived \(space.directory)")
    }
    printError("Archiving the intake directories idle for \(settings.ephemeralDays) days…")
    let intakes = try maintenance.archiveIntakes(days: settings.ephemeralDays)
    for path in intakes {
      printError("Archived the intake directory \(Paths.abbreviate(path))")
    }
    if !intakes.isEmpty {
      SpacesHistory(root: store.root, report: printError).commit("prune: archive \(intakes.count) intake directories")
    }
    printError("Looking for the scratch spaces idle for \(settings.scratchIdleDays) days…")
    let idle = try maintenance.idleScratch(days: settings.scratchIdleDays)
    let idlePaths = Set(idle.map(\.path))
    let merged = SpaceMaintenance.merged(store.list()).filter { !idlePaths.contains($0.path) }
    guard arguments.flag("archive") else {
      for space in idle {
        print("scratch\t" + space.path)
      }
      for space in merged {
        print("merged\t" + space.path)
      }
      return 0
    }
    guard !idle.isEmpty || !merged.isEmpty else {
      printError("No idle scratch space, nor any whose PRs are all merged")
      return 0
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    if !idle.isEmpty {
      let picked = try prompter.pick(
        "Scratch spaces idle for \(settings.scratchIdleDays) days to archive", items: idle.map(\.directory),
        multiple: true, preselected: Set(idle.indices))
      for index in picked {
        _ = try removeChecked(idle[index], removal: removal, settings: settings, prompter: prompter)
      }
    }
    guard !merged.isEmpty else {
      return 0
    }
    let picked = try prompter.pick(
      "Spaces whose PRs are all merged to remove (each open ticket offered Done)",
      items: merged.map { SpaceStatus.label(of: $0, status: .of($0, settings: settings)) }, multiple: true,
      preselected: Set(merged.indices)
    ).map { merged[$0] }
    let removed = removal.remove(picked, force: false, tickets: TicketQuestions())
    for archived in removed.archived {
      print(archived)
    }
    return removed.failed.isEmpty ? 0 : 1
  }

  static func networkSync(
    settings: SpacesSettings, prompter: Prompter, interactive: Bool = true
  ) -> SpaceNetworkSync {
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let pullRequests = (try? GitHubClient.api()).map { GitHubPullRequests(api: $0) }
    if pullRequests == nil {
      printError("No GitHub token: the PRs are left as they are")
    }
    return SpaceNetworkSync(
      settings: settings, trackers: Trackers.live(defaultName: settings.defaultTracker), pullRequests: pullRequests,
      contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
      reviews: pullRequests.map { SpaceReview(actions: actions, pullRequests: $0) }, report: printError)
  }

  /// Returns the ticket of a command and its tracker: in a space worktree, its branch's; else the one picked among
  /// the space's tickets, the directory's preselected, the only one picking itself.
  /// Returns the ticket of the branch of the space worktree holding the current directory, nil outside one or when its
  /// branch names none.
  private static func branchTicket(in space: Space, settings: SpacesSettings, prompter: Prompter) -> SpaceTask? {
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    guard let location = helper.locate(FileManager.default.currentDirectoryPath),
      let branch = SpaceGit.branch(at: location.directory),
      let key = settings.branchTemplate(space: space.config, repository: location.repository.name).ticket(in: branch)
    else {
      return nil
    }
    return space.config.tasks.first { $0.key == key } ?? SpaceTask(key: key)
  }

  private static func chosenTicket(in space: Space, settings: SpacesSettings, prompter: Prompter) throws -> SpaceTask {
    if let task = branchTicket(in: space, settings: settings, prompter: prompter) {
      return task
    }
    let tickets = space.tickets
    guard !tickets.isEmpty else {
      throw SpaceStore.Failure(description: "\(space.directory) has no ticket")
    }
    let key = tickets[try tickets.count == 1 ? 0 : prompter.pickOne("Ticket", items: tickets, preselected: 0)]
    return space.config.tasks.first { $0.key == key } ?? SpaceTask(key: key)
  }

  private static func transition(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    if arguments.flag("start") {
      let tickets = branchTicket(in: space, settings: settings, prompter: prompter).map { [$0.key] } ?? space.tickets
      guard !tickets.isEmpty else {
        throw SpaceStore.Failure(description: "\(space.directory) has no ticket")
      }
      trackedActions(settings: settings, prompter: prompter).startProgress(on: tickets, in: space)
      return 0
    }
    let task = try chosenTicket(in: space, settings: settings, prompter: prompter)
    let transitions = SpaceTransitions(
      trackers: Trackers.live(defaultName: settings.defaultTracker), prompter: prompter, report: printError)
    let done = try transitions.transition(
      task.key, tracker: task.tracker, filter: arguments.positionals.joined(separator: " "))
    return done == nil ? 1 : 0
  }

  private static func browse(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let trackers = Trackers.live(defaultName: settings.defaultTracker)
    var items: [(label: String, url: String)] = []
    for key in space.tickets {
      let task = space.config.tasks.first { $0.key == key }
      let url = try task?.url ?? trackers.tracker(task?.tracker).url(of: key)
      items.append(("\(key)" + (task?.title.map { ": \($0)" } ?? ""), url))
    }
    for pr in space.config.prs {
      items.append((pr.url + (pr.state.map { " (\($0))" } ?? ""), pr.url))
    }
    guard !items.isEmpty else {
      throw SpaceStore.Failure(description: "\(space.directory) has no ticket or PR")
    }
    let picked = try items.count == 1 ? 0 : prompter.pickOne("Open", items: items.map(\.label))
    try SpaceCd.openURL(items[picked].url)
    return 0
  }

  private static func agent(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let synced = try SpaceSync(settings: settings).syncLocal(space, store: SpaceStore(root: settings.root))
    print(synced.root)
    for directory in SpaceAgentsFile.extraDirectories(synced) {
      print(directory)
    }
    return 0
  }

  private static func branch(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let title = arguments.positionals.joined(separator: " ")
    guard !title.isEmpty else {
      throw SpaceStore.Failure(description: "branch needs the commit title")
    }
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    if let name = try helper.name(
      title: title, at: FileManager.default.currentDirectoryPath, givenType: arguments.value("type"))
    {
      print(name)
    }
    return 0
  }

  private static func worktree(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard let branch = arguments.positionals.first else {
      throw SpaceStore.Failure(description: "worktree needs the branch")
    }
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    print(try helper.addWorktree(branch: branch, at: FileManager.default.currentDirectoryPath))
    return 0
  }

  /// Returns the space of `--space`, else the one holding the current directory (a `root: ~` space only through
  /// `--space`), else the one picked, newest first.
  static func currentSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Space
  {
    guard let space = try currentSpace(arguments, settings: settings, prompter: prompter, offering: nil) else {
      throw SpaceStore.Failure(description: "No space picked")
    }
    return space
  }

  /// Returns the space of `--space`, else the one holding the current directory, else the one picked: the spaces already
  /// holding `pullRequest` (a PR URL) listed first and marked so, then `offering` (when set), nil when it is picked or
  /// when there is no space to pick, then the other spaces.
  private static func currentSpace(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, offering: String?,
    pullRequest: String? = nil
  ) throws -> Space? {
    let store = SpaceStore(root: settings.root)
    if let name = arguments.value("space") {
      guard let space = store.find(name) else {
        throw SpaceStore.Failure(description: "No space \(name) in \(settings.root)")
      }
      return space
    }
    let matches = store.which(FileManager.default.currentDirectoryPath, homeRoot: false)
    if matches.count == 1 {
      return matches[0].space
    }
    if matches.isEmpty, !arguments.flag("all"), let space = terminalSpace(store) {
      return space
    }
    let spaces = matches.isEmpty ? store.list().sorted { $0.directory > $1.directory } : matches.map(\.space)
    guard !spaces.isEmpty else {
      if offering != nil {
        return nil
      }
      throw SpaceStore.Failure(description: "No space in \(settings.root): create one with `space create`")
    }
    let ordered = pullRequest.map { SpaceReview.holdingFirst(spaces, url: $0) } ?? spaces.map { ($0, false) }
    let holding = ordered.filter(\.holds).map(\.space)
    let others = ordered.filter { !$0.holds }.map(\.space)
    let label = { (space: Space) in SpaceStatus.label(of: space, status: .of(space, settings: settings)) }
    let already = pullRequest.map { "  ← already holds " + SpaceReview.label($0) } ?? ""
    let items = holding.map { label($0) + already } + (offering.map { [$0] } ?? []) + others.map(label)
    let picked = try prompter.pickOne("Space", items: items)
    if picked < holding.count {
      return holding[picked]
    }
    let offered = offering == nil ? 0 : 1
    return picked < holding.count + offered ? nil : others[picked - holding.count - offered]
  }

  private static func pick(_ arguments: Arguments, prompter: Prompter) throws -> Int32 {
    var lines: [String] = []
    while let line = readLine() {
      lines.append(line)
    }
    guard !lines.isEmpty else {
      return 1
    }
    let selected = Set(arguments.values("select"))
    let preselected = Set(lines.indices.filter { selected.contains(lines[$0]) })
    let picked = try prompter.pick(
      arguments.value("title") ?? "Pick", items: lines, multiple: arguments.flag("multi"), preselected: preselected)
    for index in picked {
      print(lines[index])
    }
    return 0
  }

  private static func list(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    let spaces = SpaceStore(root: settings.root).list(archived: arguments.flag("archived"))
    if arguments.flag("json") {
      printJSON(spaces.map { SpaceSummary($0, settings: settings) })
      return 0
    }
    let reviews = spaces.filter { $0.kind == .review }
    for space in spaces where space.kind != .review {
      let repositories = space.config.repositories.count
      let ticket = space.ticket.map { " · \($0)" } ?? ""
      let mark = SpaceStatus.of(space, settings: settings).mark.map { " · \($0)" } ?? ""
      print(
        "\(space.directory)\t\(space.displayName)\(ticket) · \(repositories) \(repositories == 1 ? "repository" : "repositories")\(mark)"
      )
    }
    if !reviews.isEmpty {
      print("\nReviews")
    }
    for space in reviews {
      let pr = space.config.prs.first
      let reference = pr.flatMap { SpaceReview.reference($0.url) }
      let label = reference.map { "\($0.repository)#\($0.number)" } ?? space.displayName
      print("\(space.directory)\t\(label) · \(pr?.state ?? "unknown")")
    }
    if arguments.flag("machines") {
      for (machine, spaces) in SpaceMachines().all() {
        print("\n\(machine)" + (spaces == nil ? " (unreachable)" : ""))
        for space in spaces ?? [] {
          let ticket = space.ticket.map { " · \($0)" } ?? ""
          print("\(machine):\(space.directory)\t\(space.name)\(ticket)")
        }
      }
    }
    return 0
  }

  private static func which(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    if arguments.flag("holding") {
      return holding(arguments, settings: settings)
    }
    let path = arguments.positionals.first ?? FileManager.default.currentDirectoryPath
    let absolute = Paths.resolve(path, base: FileManager.default.currentDirectoryPath)
    let matches = SpaceStore(root: settings.root).which(absolute, homeRoot: !arguments.flag("no-home-root"))
    if arguments.flag("json") {
      printJSON(matches.map { WhichMatch(space: SpaceSummary($0.space, settings: settings), path: $0.path) })
    } else {
      for match in matches {
        print(match.space.path)
      }
    }
    return matches.isEmpty ? 1 : 0
  }

  /// A space as `list --json` and `which --json` print it.
  struct SpaceSummary: Encodable {
    var path: String
    var directory: String
    var name: String
    var kind: SpaceKind
    var ticket: String?
    var root: String
    var start: String
    var config: SpaceConfig
    var status: SpaceStatus

    init(_ space: Space, settings: SpacesSettings) {
      path = space.path
      directory = space.directory
      name = space.displayName
      kind = space.kind
      ticket = space.ticket
      root = space.root
      start = space.start
      config = space.config
      status = SpaceStatus.of(space, settings: settings)
    }
  }

  struct WhichMatch: Encodable {
    var space: SpaceSummary
    var path: String
  }

  static func printJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let data = try? encoder.encode(value) {
      OutputFormat.print(json: data)
    }
  }

  /// Prints `message` to stderr.
  static func printError(_ message: String) {
    if let line = statusLine.withLock({ $0 }) {
      line.show(message)
      return
    }
    FileHandle.standardError.write(Data((message + "\n").utf8))
  }
}
