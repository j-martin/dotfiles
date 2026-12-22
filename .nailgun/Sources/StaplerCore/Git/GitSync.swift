import Foundation

/// `git sync`: runs the `pre-sync` hooks, commits the paths of `.git-sync-autocommit` (see `GitAutocommit`), stops on
/// other uncommitted changes (submodules ignored), pulls, runs the `post-pull` hooks, stops on unpushed commits titled
/// `wip`, shows the unpushed changes, checks them and their commit messages for secrets and machine specific content
/// with gitleaks, then the LLM checks picked (see `GitLeakCheck`), each finding bypassed only once confirmed, then
/// pushes once confirmed.
///
/// Hooks are the executables of `.git-sync-hooks/<stage>/` at the top of the work tree, run there in name order, e.g.
/// `10-move`; one failing fails the sync. `post-pull` hooks get the commits before and after the pull as
/// `GIT_SYNC_BEFORE` and `GIT_SYNC_AFTER`, and run even when there is nothing to push. Each step is public, for the
/// callers doing more around them.
public struct GitSync {
  public struct Options: Equatable {
    /// Pulls, and runs the `post-pull` hooks; off to push a rewritten history, a branch that diverged from its
    /// upstream then pushed with `--force-with-lease` once confirmed.
    public var pull = true
    /// Stops after the pull and its hooks, asking nothing: what is left to push waits for a sync with a terminal.
    public var pullOnly = false
    /// The commit the comparison starts at (the commits listed, the diffs and the checks), the upstream when nil.
    public var base: String?
    /// Only runs the LLM leak check of this reviewer (`ollama`, `claude`, `copilot` or `opencode`), no other step.
    public var leakCheck: String?
    /// The part of the diff the LLM leak check starts at, counted from 1.
    public var fromPart = 1
    /// Clears the terminal first; off where the sync shows among others, e.g. `mesh sync`.
    public var clearsScreen = true
    /// Leaves the rebuild a pull calls for pending (`HomeSync.rebuildPending`), e.g. while a mesh sync needs the node
    /// the restarted daemon would close.
    public var defersRebuild = false

    public init() {}
  }

  public let options: Options
  public let console: GitConsole
  /// Where git runs: its work tree, or in it.
  public let directory: String
  /// Added to the environment of git and the hooks, e.g. `GIT_DIR` and `GIT_WORK_TREE` for a bare repository.
  public let environment: [String: String]
  /// Runs after the pull and its hooks with the commits before and after it, e.g. `HomeSync` rebuilding nailgun.
  public var afterPull: ((_ before: String, _ after: String) throws -> Void)?

  /// Returns the sync of the repository at `directory`, its git run with `environment` added, talking to `console`.
  public init(
    options: Options, console: GitConsole, directory: String = FileManager.default.currentDirectoryPath,
    environment: [String: String] = [:]
  ) {
    self.options = options
    self.console = console
    self.directory = directory
    self.environment = environment
  }

  /// The environment of the dotfiles, a bare repository with the home directory as work tree.
  public static var homeEnvironment: [String: String] {
    let home = Paths.expand("~")
    return ["GIT_DIR": "\(home)/.files.git", "GIT_WORK_TREE": home]
  }

  /// Runs the sync, every step but the ones `options` skip, and returns whether it pushed. Fails with the reason it
  /// stopped.
  @discardableResult
  public func run() throws -> Bool {
    let base = try resolvedBase()
    if let reviewer = options.leakCheck {
      try leakCheckOnly(reviewer, base: base)
      return false
    }
    clear()
    try prepare()
    if options.pull {
      try pull()
    } else {
      console.print("Skipped the pull (--no-pull).")
    }
    let unpushed = try lines(["rev-list", "\(base)..HEAD"])
    if options.pullOnly {
      console.print("Pulled; \(unpushed.count) commits left to push here (--pull-only).")
      return false
    }
    guard !unpushed.isEmpty else {
      console.print("Nothing to push.")
      return false
    }
    try abortIfWip(base: base)
    try showUnpushed(base: base)
    try checkLeaks(base: base)
    return try push()
  }

  // MARK: Steps

  /// Runs the `pre-sync` hooks, commits the paths of `.git-sync-autocommit`, then fails on other uncommitted changes.
  public func prepare() throws {
    try runHooks("pre-sync")
    try autocommit()
    try abortIfUncommitted()
  }

  /// Pulls, then runs the `post-pull` hooks and `afterPull`. Away from the terminal (e.g. for another machine), a merge
  /// commit takes its message without an editor and git asks for no credentials.
  public func pull() throws {
    let before = try text(["rev-parse", "HEAD"])
    let quiet = console.isTerminal ? [:] : ["GIT_MERGE_AUTOEDIT": "no", "GIT_TERMINAL_PROMPT": "0"]
    guard try git(["pull"], environment: quiet) == 0 else {
      throw GitFailure("Failed to pull from upstream, see the git output above.")
    }
    let after = try text(["rev-parse", "HEAD"])
    try runHooks("post-pull", environment: ["GIT_SYNC_BEFORE": before, "GIT_SYNC_AFTER": after])
    try afterPull?(before, after)
  }

  /// Returns the paths of the work tree that changed between the commits `before` and `after`.
  public func changedPaths(from before: String, to after: String) throws -> [String] {
    return try lines(["diff", "--name-only", before, after])
  }

  /// Commits the changes of the paths listed in `.git-sync-autocommit`, see `GitAutocommit`.
  public func autocommit() throws {
    let file = try topLevel() + "/" + GitAutocommit.fileName
    guard let text = try? String(contentsOfFile: file, encoding: .utf8) else {
      return
    }
    let list = GitAutocommit.parse(text)
    var changed: [String] = []
    for path in list.paths {
      let spec = ["--", path] + list.excluded
      if try !lines(["status", "--short"] + spec).isEmpty || !lines(["ls-files", "--others"] + spec).isEmpty {
        changed.append(path)
      }
    }
    guard !changed.isEmpty else {
      return
    }
    let names = changed.map(GitAutocommit.name).joined(separator: " ")
    try check(["add", "--force", "--"] + changed + list.excluded)
    try check(["commit", "--quiet", "--message", "sync, auto-commit \(names)", "--"] + changed + list.excluded)
    console.print("Auto-committed: \(names)")
  }

  /// Fails on uncommitted changes, submodules ignored, after showing them and their diff.
  public func abortIfUncommitted() throws {
    let uncommitted = try text(["status", "--short", "--ignore-submodules=all"])
    guard !uncommitted.isEmpty else {
      return
    }
    console.print("Uncommitted changes:\n\(uncommitted)\n\nDiff:")
    _ = try git(["--no-pager", "diff", "--ignore-submodules=all", "HEAD"])
    console.print()
    throw GitFailure("Uncommitted changes, commit or stash them before syncing:\n\(uncommitted)")
  }

  /// Fails when an unpushed commit's title has the word `wip`.
  public func abortIfWip(base: String) throws {
    let wip = try lines(["--no-pager", "log", "--format=%h %s", "\(base)..HEAD"]).filter(Self.isWip)
    guard wip.isEmpty else {
      let list = wip.joined(separator: "\n")
      console.print("WIP commits:\n\(list)\n")
      throw GitFailure("WIP commits, reword or squash them before syncing:\n\(list)")
    }
  }

  /// Shows the unpushed commits, their diff and the files they change.
  public func showUnpushed(base: String) throws {
    console.print("Commits:")
    _ = try git(["--no-pager", "log", "--oneline", "\(base)..HEAD"])
    console.print("\nDiff:")
    _ = try git(["--no-pager", "diff", base])
    console.print("\nModified files:")
    _ = try git(["--no-pager", "diff", "--name-only", base])
    console.print()
  }

  /// Returns whether gitleaks finds nothing in the changes from `--base`, else the upstream, committed or not, and in
  /// their commit messages: `checkLeaks`'s first check alone, asking nothing.
  public func gitleaks() throws -> Bool {
    return try GitLeakCheck.gitleaks(leakDiff(base: resolvedBase()), console: console)
  }

  /// Runs gitleaks first, fast and deterministic, then the LLM checks picked: the local model, the `$AGENT`, both (the
  /// `$AGENT` double checks the local model, with the same prompt) or none. Findings are bypassed only once confirmed.
  public func checkLeaks(base: String) throws {
    let agent = ProcessInfo.processInfo.environment["AGENT"].flatMap { $0.isEmpty ? nil : $0 } ?? "copilot"
    let local = GitLeakCheck.Reviewer.ollama(try GitLeakCheck.ollamaModel())
    let remote = GitLeakCheck.Reviewer.agent(agent)
    let diff = try leakDiff(base: base)
    if try !GitLeakCheck.gitleaks(diff, console: console) {
      try bypass("gitleaks", reason: "Secrets found by gitleaks (redacted above), not pushing.")
    }
    let choices = ["\(local.name) + \(remote.name)", remote.name, local.name, "Skip"]
    let choice: Int
    do {
      choice = try console.pickOne("LLM leak checks to run:", items: choices)
    } catch is PromptCancelled {
      throw GitFailure("No LLM leak check picked.")
    }
    if choice == 3 {
      console.print("Skipped the LLM leak checks.")
    }
    for (reviewer, picked) in [(local, choice == 0 || choice == 2), (remote, choice == 0 || choice == 1)] where picked {
      let check = GitLeakCheck(reviewer: reviewer, fromPart: options.fromPart, console: console)
      if let reason = try check.check(diff) {
        try bypass(reviewer.name, reason: reason)
      }
    }
    console.print()
  }

  /// Pushes once confirmed, with `--force-with-lease` when the branch diverged from its upstream, and returns whether it
  /// pushed.
  @discardableResult
  public func push() throws -> Bool {
    let upstream = try text(["rev-parse", "--abbrev-ref", "@{upstream}"])
    let replaced = try lines(["rev-list", "HEAD..@{upstream}"]).count
    var arguments = ["push", "--no-verify"]
    if replaced == 0 {
      guard try console.confirm("Push to \(upstream)?", default: true) else {
        return false
      }
    } else {
      console.print("The branch diverged from \(upstream): \(replaced) of its commits would be replaced.")
      guard try console.confirm("Force-push (--force-with-lease) to \(upstream)?", default: false) else {
        return false
      }
      arguments.append("--force-with-lease")
    }
    guard try git(arguments) == 0 else {
      throw GitFailure("Failed to push to \(upstream), see the git output above.")
    }
    return true
  }

  // MARK: Helpers

  /// Runs only the LLM leak check of `name` on the unpushed changes.
  private func leakCheckOnly(_ name: String, base: String) throws {
    let reviewer: GitLeakCheck.Reviewer
    switch name {
    case "ollama": reviewer = .ollama(try GitLeakCheck.ollamaModel())
    case "claude", "copilot", "opencode": reviewer = .agent(name)
    default: throw GitFailure("Unknown leak check reviewer: \(name) (ollama, claude, copilot or opencode).")
    }
    guard try !lines(["rev-list", "\(base)..HEAD"]).isEmpty else {
      console.print("Nothing to check.")
      return
    }
    let check = GitLeakCheck(reviewer: reviewer, fromPart: options.fromPart, console: console)
    if let reason = try check.check(try leakDiff(base: base)) {
      throw GitFailure(reason)
    }
  }

  /// Asks whether to bypass the findings of the check `name`, shown above, failing with `reason` unless confirmed. Test
  /// fixtures of secret scanners are fake secrets the checks cannot tell apart.
  private func bypass(_ name: String, reason: String) throws {
    guard
      try console.confirm("Bypass the findings of \(name), e.g. fake secrets of tests, and continue?", default: false)
    else {
      throw GitFailure(reason)
    }
    console.print("Bypassed the findings of \(name).")
  }

  private func leakDiff(base: String) throws -> String {
    let diff = try output(["--no-pager", "diff", "-U0", base])
    let commits = try lines(["--no-pager", "log", "--format=%h", "\(base)..HEAD"])
    let messages = commits.isEmpty ? "" : try output(["--no-pager", "log", "--format=%B", "\(base)..HEAD"])
    return GitLeakCheck.leakDiff(diff: diff, messages: messages)
  }

  /// Returns the commit of `--base`, else the upstream.
  private func resolvedBase() throws -> String {
    guard let base = options.base else {
      return "@{upstream}"
    }
    let captured = try Shell.capture(
      "git", ["rev-parse", "--verify", "--quiet", "\(base)^{commit}"], in: directory, environment: environment)
    let commit = String(decoding: captured.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard captured.status == 0, !commit.isEmpty else {
      throw GitFailure("Not a commit after --base: \(base).")
    }
    return commit
  }

  /// Runs the executable files of `.git-sync-hooks/<stage>/`, in name order, at the top of the work tree.
  private func runHooks(_ stage: String, environment added: [String: String] = [:]) throws {
    let top = try topLevel()
    let directory = "\(top)/.git-sync-hooks/\(stage)"
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    for name in names.sorted() {
      let hook = "\(directory)/\(name)"
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: hook, isDirectory: &isDirectory), !isDirectory.boolValue,
        FileManager.default.isExecutableFile(atPath: hook)
      else {
        continue
      }
      let status = try console.run(
        hook, [], in: top, environment: environment.merging(added) { _, new in new })
      guard status == 0 else {
        throw GitFailure("The \(stage) hook .git-sync-hooks/\(stage)/\(name) failed, see above.")
      }
    }
  }

  /// Clears the terminal and its scrollback, so the sync's output starts at the top; not one shown among others.
  private func clear() {
    guard options.clearsScreen, console.isTerminal else {
      return
    }
    if ProcessInfo.processInfo.environment["TMUX"] != nil {
      _ = try? Shell.capture("tmux", ["clear-history"])
      _ = try? Shell.capture("tmux", ["send-keys", "C-l"])
    } else {
      console.print("\u{1b}[H\u{1b}[2J\u{1b}[3J")
    }
  }

  private func topLevel() throws -> String {
    return try text(["rev-parse", "--show-toplevel"])
  }

  /// Runs git attached to the console, and returns its exit status.
  @discardableResult
  private func git(_ arguments: [String], environment added: [String: String] = [:]) throws -> Int32 {
    return try console.run(
      "git", arguments, in: directory, environment: environment.merging(added) { _, new in new })
  }

  /// Runs git attached to the console, failing when it fails.
  private func check(_ arguments: [String]) throws {
    let status = try git(arguments)
    guard status == 0 else {
      throw GitFailure("git \(arguments.joined(separator: " ")) failed (\(status)), see above.")
    }
  }

  /// Returns what git prints, failing with its errors when it fails.
  private func output(_ arguments: [String]) throws -> String {
    let captured = try Shell.capture("git", arguments, in: directory, environment: environment)
    guard captured.status == 0 else {
      let errors = String(decoding: captured.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      throw GitFailure("git \(arguments.joined(separator: " ")) failed (\(captured.status)): \(errors)")
    }
    return String(decoding: captured.output, as: UTF8.self)
  }

  private func text(_ arguments: [String]) throws -> String {
    return try output(arguments).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func lines(_ arguments: [String]) throws -> [String] {
    return try output(arguments).split(separator: "\n").map(String.init)
  }

  /// Returns whether the commit line `line` has the word `wip`, case ignored, as `grep -iw` finds it.
  static func isWip(_ line: String) -> Bool {
    return line.range(of: #"(?<![A-Za-z0-9_])wip(?![A-Za-z0-9_])"#, options: [.regularExpression, .caseInsensitive])
      != nil
  }
}
