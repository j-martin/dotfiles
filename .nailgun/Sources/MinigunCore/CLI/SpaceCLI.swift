import Foundation

/// The `space` commands shared by `minigun` and `nailgun space`, so arguments and flags are identical.
public enum SpaceCLI {
  /// The version `nailgun` compares with a box's `minigun`.
  public static let version = "0.1.0"

  /// Returns the usage text of `program`, e.g. `minigun` or `nailgun space`.
  public static func usage(program: String) -> String {
    return """
      Usage: \(program) <command> [options]

      Commands:
        create <name|ticket> [--repo <org/repo|path>]... [--symlink <org/repo|path>]... [--group <title>]...
               [--type <type>] [--no-repos]
                                                 Create ~/src/spaces/<YYYYMMDD>-<name> with its space.yaml and the
                                                 repos as worktrees on new branches (or symlinks), cloning missing
                                                 ones; without repos or groups, picks groups then repos; prints its
                                                 path (alias msc)
        add [--space <space>] [--repo …]... [--symlink …]... [--group <title>]... [--type <type>]
                                                 Add repos to the current space, its groups' remaining repos listed
                                                 first (alias msa)
        context add <url|folder> [--note <why>] [--space <space>]
                                                 Add a context to the space: a folder linked in contexts/, or a URL
                                                 listed in its AGENTS.md (alias msx)
        pr add <url> [--draft] [--space <space>] Append a pull request to the space's prs (what the gh pr create
                                                 wrapper uses)
        agent [--space <space>]                  Regenerate the space's AGENTS.md, then print its root and the
                                                 folders agents need (--add-dir), one per line (what msg uses)
        branch <commit title> [--type <type>]   Print the branch of a commit in the space repo of the current folder,
                                                 from the branch template and the space's ticket (what gnc uses);
                                                 prints nothing outside a space with a ticket
        worktree <branch>                        Add a worktree of the current space worktree's repo on the new
                                                 branch, from origin/HEAD, printing its folder (what gnc uses)
        repos [--refresh] [--json]               List the GitHub repos of the picker (cached, refreshed daily in the
                                                 background), fetching them again with --refresh
        clone <repo|org/repo|url>...             Clone into ~/src/<forge>/<org>/<repo> unless there, printing the
                                                 folders (what gco uses)
        list [--archived] [--json]               List the spaces, most recent first (alias msl)
        which [path] [--json] [--no-home-root]   Print the space holding a path, the current folder by default; every
                                                 space linking it when several do; with --no-home-root, a `root: ~`
                                                 space (dotfiles) holds nothing
        sync [--space <space>]                   Sync space.yaml's repos and the contexts/ links (alias msy)
        pick [--multi] [--title <title>] [--select <line>]...
                                                 Pick lines of stdin with the terminal picker (fzf's matching, typos
                                                 tolerated), printing the picked ones; --select marks lines first
        version                                  Print the version
        help                                     Show this help

      A space is a folder name, a folder name without its date, or a path. Branch types: \
      \(BranchTemplate.types.joined(separator: " ")).
      """
  }

  /// Runs the command in `arguments` with `prompter` and returns the exit code. Messages go to stderr; paths and
  /// listings to stdout.
  public static func run(_ arguments: [String], program: String, prompter: Prompter = TerminalPrompter()) -> Int32 {
    let settings = SpacesSettings.load { path, error in
      printError("Could not read \(path): \(error)")
    }
    let command = arguments.first
    do {
      let parsed = try Arguments(
        Array(arguments.dropFirst()), valued: ["repo", "symlink", "type", "space", "title", "select", "group", "note"])
      switch command {
      case "create":
        return try create(parsed, settings: settings, prompter: prompter)
      case "add":
        return try add(parsed, settings: settings, prompter: prompter)
      case "list":
        return list(parsed, settings: settings)
      case "which":
        return which(parsed, settings: settings)
      case "sync":
        let space = try currentSpace(parsed, settings: settings, prompter: prompter)
        let synced = try SpaceSync(settings: settings).syncLocal(space, store: SpaceStore(root: settings.root))
        print(synced.path)
        return 0
      case "context":
        return try context(parsed, settings: settings, prompter: prompter)
      case "pr":
        return try pullRequest(parsed, settings: settings, prompter: prompter)
      case "agent":
        return try agent(parsed, settings: settings, prompter: prompter)
      case "branch":
        return try branch(parsed, settings: settings, prompter: prompter)
      case "worktree":
        return try worktree(parsed, settings: settings, prompter: prompter)
      case "repos":
        return try repos(parsed)
      case "clone":
        return try clone(parsed, settings: settings)
      case "pick":
        return try pick(parsed, prompter: prompter)
      case "version", "--version":
        print(version)
        return 0
      case nil, "help", "--help":
        print(usage(program: program))
        return 0
      default:
        printError(usage(program: program))
        return 2
      }
    } catch {
      printError("\(error)")
      return 1
    }
  }

  private static func create(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    var typed = arguments.positionals.joined(separator: " ")
    if typed.isEmpty {
      typed = try prompter.text("Space name or ticket", initial: "")
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let selection = try requestedRepos(arguments, settings: settings, prompter: prompter)
    let space = try actions.create(typed: typed, repos: selection.requests, type: arguments.value("type"))
    try actions.record(groups: selection.groups, in: space)
    print(space.path)
    return 0
  }

  private static func add(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let present = Set(space.config.repos.map { $0.repo.split(separator: "/").suffix(2).joined(separator: "/") })
    let selection = try requestedRepos(
      arguments, settings: settings, prompter: prompter, offerGroups: space.config.groups, exclude: present)
    guard !selection.requests.isEmpty else {
      printError("No repo to add")
      return 1
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let added = try actions.add(to: space, repos: selection.requests, type: arguments.value("type"))
    try actions.record(groups: selection.groups, in: added)
    print(added.path)
    return 0
  }

  /// Returns the repos of `--repo`, `--symlink` and `--group`, cloned when missing, else those picked; none with
  /// `--no-repos`.
  private static func requestedRepos(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, offerGroups: [String] = [],
    exclude: Set<String> = []
  ) throws -> RepoPicker.Selection {
    let clones = LocalRepos.list(checkouts: settings.checkouts)
    var rows: [RepoPicker.Row] = []
    for (references, kind) in [
      (arguments.values("repo"), SpaceRepoKind.worktree), (arguments.values("symlink"), .symlink),
    ] {
      for reference in references {
        if let clone = LocalRepos.resolve(reference, in: clones) {
          rows.append(RepoPicker.Row(repo: clone.name, kind: kind, source: "cloned", path: clone.path))
        } else if let target = GitClone.target(reference) {
          rows.append(RepoPicker.Row(repo: target.name, kind: kind, source: nil))
        } else {
          throw SpaceStore.Failure(description: "\(reference) names no repo")
        }
      }
    }
    let groups = arguments.values("group")
    for group in groups where !settings.repoGroups.contains(where: { $0.title == group }) {
      throw SpaceStore.Failure(description: "No repo group \(group)")
    }
    for expanded in RepoGroups.expand(groups, in: settings.repoGroups)
    where !rows.contains(where: { $0.repo == expanded.repo }) {
      rows.append(RepoPicker.Row(repo: expanded.repo, kind: expanded.kind, source: expanded.group))
    }
    let explicit = !rows.isEmpty || arguments.flag("no-repos")
    let picker = RepoPicker(
      settings: settings, prompter: prompter, report: printError, gitHubRepos: explicit ? [] : gitHubRepos(),
      saveGroup: savePrivateGroup)
    if explicit {
      let wanted = rows.filter { !exclude.contains($0.repo) }
      return RepoPicker.Selection(requests: try picker.resolve(wanted, clones: clones), groups: groups)
    }
    return try picker.pick(offerGroups: offerGroups, exclude: exclude)
  }

  /// Returns the cached GitHub repos: fetched now when there is no cache yet, and refreshed in the background when it
  /// is older than a day.
  private static func gitHubRepos() -> [String] {
    if let cache = GitHubRepoList.load() {
      if Date().timeIntervalSince(cache.updated) > 24 * 3600 {
        refreshInBackground()
      }
      return cache.repos
    }
    guard GitHubClient.hasToken else {
      return []
    }
    printError("Fetching your GitHub repos once, `space repos --refresh` fetches them again…")
    do {
      return try GitHubRepoList.refresh(try GitHubClient.api()).repos
    } catch {
      printError("Could not list your GitHub repos, showing the clones only: \(error)")
      return []
    }
  }

  /// Starts `<this program> space repos --refresh` without waiting for it.
  private static func refreshInBackground() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    process.arguments = ["space", "repos", "--refresh"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }

  /// Appends `group` to `spaces.repoGroups` of the private settings.
  private static func savePrivateGroup(_ group: RepoGroup) throws {
    let path = YAMLSettings.privatePath
    let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try RepoGroups.append(group, to: text).write(toFile: path, atomically: true, encoding: .utf8)
  }

  private static func repos(_ arguments: Arguments) throws -> Int32 {
    let repos = arguments.flag("refresh") ? try GitHubRepoList.refresh(try GitHubClient.api()).repos : gitHubRepos()
    if arguments.flag("json") {
      printJSON(repos)
    } else {
      for repo in repos {
        print(repo)
      }
    }
    return 0
  }

  private static func clone(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let targets = try arguments.positionals.map { reference -> GitClone.Target in
      guard let target = GitClone.target(reference) else {
        throw SpaceStore.Failure(description: "\(reference) names no repo; a bare name needs GITHUB_WORK_ORG")
      }
      return target
    }
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "clone needs a repo, e.g. `clone org/repo`")
    }
    let result = GitClone.clone(targets, checkouts: settings.checkouts)
    for target in targets {
      if let folder = result.folders[target.path] {
        print(folder)
      }
    }
    result.failures.forEach(printError)
    return result.failures.isEmpty ? 0 : 1
  }

  private static func context(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard arguments.positionals.first == "add", arguments.positionals.count == 2 else {
      throw SpaceStore.Failure(description: "usage: context add <url|folder> [--note <why>]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addContext(arguments.positionals[1], note: arguments.value("note"), to: space)
    return 0
  }

  private static func pullRequest(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Int32
  {
    guard arguments.positionals.first == "add", arguments.positionals.count == 2 else {
      throw SpaceStore.Failure(description: "usage: pr add <url> [--draft]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addPullRequest(
      arguments.positionals[1], state: arguments.flag("draft") ? "draft" : "open", to: space)
    return 0
  }

  private static func agent(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let synced = try SpaceSync(settings: settings).syncLocal(space, store: SpaceStore(root: settings.root))
    print(synced.root)
    for folder in SpaceAgentsFile.extraFolders(synced) {
      print(folder)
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

  /// Returns the space of `--space`, else the one holding the current folder (a `root: ~` space only through
  /// `--space`), else the one picked, newest first.
  private static func currentSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Space
  {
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
    let spaces = matches.isEmpty ? store.list().sorted { $0.folder > $1.folder } : matches.map(\.space)
    guard !spaces.isEmpty else {
      throw SpaceStore.Failure(description: "No space in \(settings.root): create one with `space create`")
    }
    return spaces[try prompter.pickOne("Space", items: spaces.map(\.folder))]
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
      printJSON(spaces.map(SpaceSummary.init))
      return 0
    }
    for space in spaces {
      let repos = space.config.repos.count
      let ticket = space.ticket.map { " · \($0)" } ?? ""
      print("\(space.folder)\t\(space.displayName)\(ticket) · \(repos) repo\(repos == 1 ? "" : "s")")
    }
    return 0
  }

  private static func which(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    let path = arguments.positionals.first ?? FileManager.default.currentDirectoryPath
    let absolute = Paths.resolve(path, base: FileManager.default.currentDirectoryPath)
    let matches = SpaceStore(root: settings.root).which(absolute, homeRoot: !arguments.flag("no-home-root"))
    if arguments.flag("json") {
      printJSON(matches.map { WhichMatch(space: SpaceSummary($0.space), path: $0.path) })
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
    var folder: String
    var name: String
    var kind: SpaceKind
    var ticket: String?
    var root: String
    var config: SpaceConfig

    init(_ space: Space) {
      path = space.path
      folder = space.folder
      name = space.displayName
      kind = space.kind
      ticket = space.ticket
      root = space.root
      config = space.config
    }
  }

  struct WhichMatch: Encodable {
    var space: SpaceSummary
    var path: String
  }

  private static func printJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let data = try? encoder.encode(value) {
      print(String(decoding: data, as: UTF8.self))
    }
  }

  /// Prints `message` to stderr.
  static func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
  }
}
