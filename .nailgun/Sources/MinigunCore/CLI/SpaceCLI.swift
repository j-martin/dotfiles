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
        create <name|ticket> [--repo <org/repo|path>]... [--symlink <org/repo|path>]... [--type <type>] [--no-repos]
                                                 Create ~/src/spaces/<YYYYMMDD>-<name> with its space.yaml and the
                                                 repos as worktrees on new branches (or symlinks), picking them when
                                                 none is given; prints its path (alias msc)
        add [--space <space>] [--repo …]... [--symlink …]... [--type <type>]
                                                 Add repos to the current space (alias msa)
        list [--archived] [--json]               List the spaces, most recent first (alias msl)
        which [path] [--json]                    Print the space holding a path, the current folder by default; every
                                                 space linking it when several do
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
        Array(arguments.dropFirst()), valued: ["repo", "symlink", "type", "space", "title", "select"])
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
    let repos = try requestedRepos(arguments, settings: settings, prompter: prompter, exclude: [])
    let space = try actions.create(typed: typed, repos: repos, type: arguments.value("type"))
    print(space.path)
    return 0
  }

  private static func add(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let present = Set(space.config.repos.map { Paths.expand($0.repo) })
    let repos = try requestedRepos(arguments, settings: settings, prompter: prompter, exclude: present)
    guard !repos.isEmpty else {
      printError("No repo to add")
      return 1
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    print(try actions.add(to: space, repos: repos, type: arguments.value("type")).path)
    return 0
  }

  /// Returns the repos of `--repo` and `--symlink`, else those picked among the clones, none with `--no-repos`.
  private static func requestedRepos(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, exclude: Set<String>
  ) throws -> [RepoRequest] {
    let clones = LocalRepos.list(checkouts: settings.checkouts)
    var requests: [RepoRequest] = []
    for (references, kind) in [
      (arguments.values("repo"), SpaceRepoKind.worktree), (arguments.values("symlink"), .symlink),
    ] {
      for reference in references {
        guard let repo = LocalRepos.resolve(reference, in: clones) else {
          throw SpaceStore.Failure(
            description: "\(reference) is not a clone in \(settings.checkouts): clone it first, e.g. with gco")
        }
        requests.append(RepoRequest(repo: repo, kind: kind))
      }
    }
    if !requests.isEmpty || arguments.flag("no-repos") {
      return requests
    }
    let candidates = clones.filter { !exclude.contains($0.path) }
    guard !candidates.isEmpty else {
      return []
    }
    let picked = try prompter.pick(
      "Repos to add as worktrees (none to skip)", items: candidates.map(\.name), multiple: true, preselected: [])
    return picked.map { RepoRequest(repo: candidates[$0]) }
  }

  /// Returns the space of `--space`, else the one holding the current folder, else the one picked.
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
    let matches = store.which(FileManager.default.currentDirectoryPath)
    if matches.count == 1 {
      return matches[0].space
    }
    let spaces = matches.isEmpty ? store.list() : matches.map(\.space)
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
    let matches = SpaceStore(root: settings.root).which(absolute)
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
