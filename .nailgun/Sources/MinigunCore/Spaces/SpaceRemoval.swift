import Foundation

/// A terminal of Herdr's core (`hc`).
public struct SpaceTerminal: Equatable, Sendable {
  public var address: String
  public var cwd: String
  /// e.g. `claude-code`, empty for a shell.
  public var agent: String
  /// e.g. `working`, `blocked` or `done`, empty when unknown.
  public var status: String
  /// Its `jm.session` label, `<tool>:<session id>`, e.g. `claude:1f2e…`, empty when unknown.
  public var session: String

  public init(address: String, cwd: String, agent: String = "", status: String = "", session: String = "") {
    self.address = address
    self.cwd = cwd
    self.agent = agent
    self.status = status
    self.session = session
  }

  /// Returns the shell command resuming its agent's session in `folder`, nil without a session of a known agent.
  public func resumeCommand(in folder: String) -> String? {
    let parts = session.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, !parts[1].isEmpty else {
      return nil
    }
    let cd = "cd \(Shell.quote(folder)) && "
    switch parts[0] {
    case "claude", "copilot":
      return cd + "\(parts[0]) --resume=\(Shell.quote(parts[1]))"
    case "opencode":
      return cd + "opencode --session \(Shell.quote(parts[1]))"
    default:
      return nil
    }
  }

  /// Whether an agent is busy in it, so removing its space would cut it off.
  public var isBusy: Bool {
    return status == "working" || status == "blocked"
  }

  /// What a prompt shows, e.g. `t7 claude-code (working) in api-feat-plt-1-fix`.
  public func label(in space: Space) -> String {
    let place = cwd.hasPrefix(space.path + "/") ? String(cwd.dropFirst(space.path.count + 1)) : "the root"
    let what = agent.isEmpty ? "shell" : agent
    return "\(address) \(what)" + (status.isEmpty ? "" : " (\(status))") + " in \(place)"
  }
}

/// The terminals of a space and how to end them.
public protocol SpaceTerminals {
  /// Returns the terminals of `space`: labeled `jm.space=<path>`, or working in its folder.
  func terminals(of space: Space) throws -> [SpaceTerminal]
  /// Ends the terminal and removes it.
  func end(_ terminal: SpaceTerminal) throws
  /// Labels the terminal `jm.space=<space>`, so jm-tidy keeps it in that space.
  func label(_ terminal: SpaceTerminal, space: Space) throws
  /// Types `text` then Enter in the terminal, e.g. a `cd` in a shell.
  func send(_ terminal: SpaceTerminal, _ text: String) throws
  /// Ends the agent of the terminal with `/exit`, then runs `command` in the shell it leaves.
  func restart(_ terminal: SpaceTerminal, with command: String) throws
  /// Returns the id of the Herdr space standing for `space`, nil without one or without the Herdr app.
  func herdrSpace(of space: Space) -> String?
  /// Renames the Herdr space `id` to `name`.
  func renameHerdrSpace(_ id: String, to name: String) throws
}

extension SpaceTerminals {
  /// Sends a shell in the terminal to `folder`, or restarts its agent there when idle with a known session. Returns
  /// false for an agent left to restart by hand.
  func relocate(_ terminal: SpaceTerminal, to folder: String) throws -> Bool {
    guard !terminal.agent.isEmpty else {
      try send(terminal, "cd \(Shell.quote(folder))")
      return true
    }
    guard !terminal.isBusy, let command = terminal.resumeCommand(in: folder) else {
      return false
    }
    try restart(terminal, with: command)
    return true
  }
}

/// The terminals through `hc`; none where `hc` is missing.
public struct HerdrTerminals: SpaceTerminals {
  public init() {}

  struct Listing: Decodable {
    struct Terminal: Decodable {
      var address: String
      var cwd: String?
      var agent: String?
      var status: String?
      var labels: [String: String]?
    }

    var terminals: [Terminal]
  }

  /// What `hc get` tells of the program in front.
  struct Details: Decodable {
    struct Foreground: Decodable {
      var argv: [String]?
    }

    var foreground: Foreground?
  }

  static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "-zsh", "-bash"]
  /// Seconds an agent gets to exit before its restart is given up.
  static let exitTimeout = 15

  /// Returns the agent `hc` reports, empty for none or for a shell, which `hc` reports as its agent, e.g. `zsh`.
  static func agent(_ reported: String?) -> String {
    guard let reported, !shells.contains(reported) else {
      return ""
    }
    return reported
  }

  public func terminals(of space: Space) throws -> [SpaceTerminal] {
    guard Shell.which("hc") != nil else {
      return []
    }
    func list(_ arguments: [String]) throws -> [SpaceTerminal] {
      let data = try Shell.run("hc", ["ls", "--json"] + arguments)
      return try JSONDecoder().decode(Listing.self, from: data).terminals.map {
        SpaceTerminal(
          address: $0.address, cwd: $0.cwd ?? "", agent: Self.agent($0.agent), status: $0.status ?? "",
          session: $0.labels?["jm.session"] ?? "")
      }
    }
    let labeled = try list(["--label", "jm.space=\(space.path)"])
    let inside = try list([]).filter { $0.cwd == space.path || $0.cwd.hasPrefix(space.path + "/") }
    return labeled + inside.filter { terminal in !labeled.contains { $0.address == terminal.address } }
  }

  public func end(_ terminal: SpaceTerminal) throws {
    try Shell.run("hc", ["kill", terminal.address])
    try Shell.run("hc", ["rm", terminal.address])
  }

  public func label(_ terminal: SpaceTerminal, space: Space) throws {
    try Shell.run("hc", ["label", terminal.address, "jm.space=\(space.path)"])
  }

  public func send(_ terminal: SpaceTerminal, _ text: String) throws {
    try Shell.run("hc", ["send", terminal.address, text])
  }

  public func restart(_ terminal: SpaceTerminal, with command: String) throws {
    try send(terminal, "/exit")
    for _ in 0..<Self.exitTimeout {
      Thread.sleep(forTimeInterval: 1)
      let data = try Shell.run("hc", ["get", terminal.address, "--json"])
      let program = try JSONDecoder().decode(Details.self, from: data).foreground?.argv?.first ?? ""
      if Self.shells.contains(URL(fileURLWithPath: program).lastPathComponent) {
        try send(terminal, command)
        return
      }
    }
    throw SpaceStore.Failure(description: "its agent did not exit within \(Self.exitTimeout) seconds")
  }

  public func herdrSpace(of space: Space) -> String? {
    guard Shell.which("herdr-app") != nil, let window = try? LiveHerdr().layout() else {
      return nil
    }
    let labeled = Set(
      ((try? Shell.run("hc", ["ls", "--json", "--label", "jm.space=\(space.path)"]))
        .flatMap { try? JSONDecoder().decode(Listing.self, from: $0) }?.terminals ?? []).map(\.address))
    return window.space(of: space, labeled: labeled)?.id
  }

  public func renameHerdrSpace(_ id: String, to name: String) throws {
    let data = try JSONSerialization.data(withJSONObject: ["id": id, "name": name], options: [.sortedKeys])
    try Shell.run("herdr-app", ["do", "space.rename", String(decoding: data, as: UTF8.self)])
  }
}

/// `space rm` and `space restore`: archiving a space to `<root>/.archive/` once its terminals, worktrees and
/// symlinks are gone (local branches kept), and bringing it back.
public struct SpaceRemoval {
  public var actions: SpaceActions
  public var terminals: SpaceTerminals

  /// Returns the removal helper.
  public init(actions: SpaceActions, terminals: SpaceTerminals) {
    self.actions = actions
    self.terminals = terminals
  }

  /// Removes `space`: its terminals (asking first while an agent is busy), its worktrees (asking about dirty ones)
  /// and symlinks, then offers Done for its tickets and archives its folder. Returns the archived folder, nil when
  /// aborted.
  @discardableResult
  public func remove(_ space: Space) throws -> String? {
    let prompter = actions.prompter
    let running = try terminals.terminals(of: space)
    if !running.isEmpty {
      let busy = running.filter(\.isBusy)
      let list = running.map { "  " + $0.label(in: space) }.joined(separator: "\n")
      let question =
        busy.isEmpty
        ? "End the \(running.count) terminal(s) of \(space.folder)?\n\(list)"
        : "\(busy.count) agent(s) still busy in \(space.folder): end every terminal anyway?\n\(list)"
      guard try prompter.confirm(question, default: busy.isEmpty) else {
        return nil
      }
      actions.report("Ending the \(running.count) terminal(s) of \(space.folder)…")
      let ending = Concurrent.Shared(terminals)
      let failures = Concurrent.Locked([String]())
      Concurrent.perform(running.count) { index in
        do {
          try ending.value.end(running[index])
        } catch {
          failures.withLock { $0.append("\(running[index].address): \(error)") }
        }
      }
      let failed = failures.withLock { $0 }
      guard failed.isEmpty else {
        throw SpaceStore.Failure(description: "Could not end every terminal:\n" + failed.joined(separator: "\n"))
      }
    }
    for repo in space.config.repos {
      let folder = space.path + "/" + repo.path
      switch repo.kind {
      case .symlink:
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: folder)) != nil {
          try FileManager.default.removeItem(atPath: folder)
        }
      case .worktree:
        guard FileManager.default.fileExists(atPath: folder) else {
          continue
        }
        let dirty = !((try? SpaceGit.git(["status", "--porcelain"], in: folder)) ?? "").isEmpty
        if dirty {
          let choice = try prompter.pickOne(
            "\(repo.path) has uncommitted changes", items: ["Remove it anyway, losing them", "Abort"], preselected: 1)
          guard choice == 0 else {
            return nil
          }
        }
        let checkout = SpaceGit.mainCheckout(ofWorktree: folder) ?? Paths.expand(repo.repo)
        actions.report("Removing \(repo.path)…")
        try SpaceGit.git(["worktree", "remove"] + (dirty ? ["--force"] : []) + [folder], in: checkout)
        actions.report("Removed \(repo.path)" + (repo.branch.map { ", keeping \($0)" } ?? ""))
      }
    }
    try offerDone(space)
    let archive = actions.store.root + "/" + SpaceStore.archiveFolder
    try FileManager.default.createDirectory(atPath: archive, withIntermediateDirectories: true)
    var target = archive + "/" + space.folder
    var number = 2
    while FileManager.default.fileExists(atPath: target) {
      target = archive + "/" + space.folder + "-\(number)"
      number += 1
    }
    try FileManager.default.moveItem(atPath: space.path, toPath: target)
    try ISO8601DateFormatter().string(from: Date()).write(
      toFile: target + "/" + SpaceMaintenance.archivedAtFile, atomically: true, encoding: .utf8)
    actions.report("Archived \(space.folder) to \(Paths.abbreviate(target))")
    return target
  }

  /// Offers Done for each ticket of `space`, saying which other spaces hold it.
  func offerDone(_ space: Space) throws {
    guard let tracking = actions.tracking else {
      return
    }
    let others = actions.store.list().filter { $0.path != space.path }
    for ticket in space.tickets {
      let holders = others.filter { $0.tickets.contains(ticket) }.map(\.folder)
      let also = holders.isEmpty ? "" : " (also in \(holders.joined(separator: ", ")))"
      guard try actions.prompter.confirm("Move \(ticket) to Done?\(also)", default: holders.isEmpty) else {
        continue
      }
      let name = space.config.tasks.first { $0.key == ticket }?.tracker
      do {
        if try !tracking.move(ticket, tracker: name, from: nil, to: .done, preferred: "Done") {
          actions.report("\(ticket) is already done")
        }
      } catch let cancelled as PromptCancelled {
        throw cancelled
      } catch {
        actions.report("Could not move \(ticket) to Done: \(error)")
      }
    }
  }

  /// Moves the archived `space` back, recreating its worktrees on their kept branches and its symlinks. Returns the
  /// space.
  public func restore(_ space: Space) throws -> Space {
    let target = actions.store.root + "/" + space.folder
    guard !FileManager.default.fileExists(atPath: target) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(target)) already exists")
    }
    try FileManager.default.moveItem(atPath: space.path, toPath: target)
    try? FileManager.default.removeItem(atPath: target + "/" + SpaceMaintenance.archivedAtFile)
    var failures: [String] = []
    for repo in space.config.repos {
      let folder = target + "/" + repo.path
      let checkout = Paths.expand(repo.repo)
      do {
        switch repo.kind {
        case .symlink:
          try FileManager.default.createSymbolicLink(atPath: folder, withDestinationPath: checkout)
        case .worktree:
          guard let branch = repo.branch else {
            failures.append("\(repo.path): no branch recorded")
            continue
          }
          try SpaceGit.addWorktree(repo: checkout, path: folder, branch: branch)
        }
        actions.report("Restored \(repo.path)")
      } catch {
        failures.append("\(repo.path): \(error)")
      }
    }
    let restored = try SpaceSync(settings: actions.settings, report: actions.report).syncLocal(
      actions.store.load(target), store: actions.store)
    guard failures.isEmpty else {
      throw SpaceStore.Failure(description: "Restored with failures:\n" + failures.joined(separator: "\n"))
    }
    return restored
  }
}
