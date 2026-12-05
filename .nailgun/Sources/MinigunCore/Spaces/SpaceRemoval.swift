import Foundation

/// A terminal of Herdr's core (`hc`).
public struct SpaceTerminal: Equatable, Sendable {
  public var address: String
  public var cwd: String
  /// e.g. `claude-code`, empty for a shell.
  public var agent: String
  /// e.g. `working`, `blocked` or `done`, empty when unknown.
  public var status: String

  public init(address: String, cwd: String, agent: String = "", status: String = "") {
    self.address = address
    self.cwd = cwd
    self.agent = agent
    self.status = status
  }

  /// Whether an agent is busy in it, so removing its space would cut it off.
  public var isBusy: Bool {
    return status == "working" || status == "blocked"
  }

  /// What a prompt shows, e.g. `t7 claude-code (working) in api-PLT-1`.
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
    }

    var terminals: [Terminal]
  }

  public func terminals(of space: Space) throws -> [SpaceTerminal] {
    guard Shell.which("hc") != nil else {
      return []
    }
    func list(_ arguments: [String]) throws -> [SpaceTerminal] {
      let data = try Shell.run("hc", ["ls", "--json"] + arguments)
      return try JSONDecoder().decode(Listing.self, from: data).terminals.map {
        SpaceTerminal(address: $0.address, cwd: $0.cwd ?? "", agent: $0.agent ?? "", status: $0.status ?? "")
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
      for terminal in running {
        try terminals.end(terminal)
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
