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

  /// Returns the shell command resuming its agent's session in `directory`, nil without a session of a known agent.
  public func resumeCommand(in directory: String) -> String? {
    let parts = session.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, !parts[1].isEmpty else {
      return nil
    }
    let cd = "cd \(Shell.quote(directory)) && "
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
  /// Returns the terminals of `space`: labeled `jm.space=<path>`, or working in its directory.
  func terminals(of space: Space) throws -> [SpaceTerminal]
  /// Ends the terminal and removes it.
  func end(_ terminal: SpaceTerminal) throws
  /// Labels the terminal `jm.space=<space>`, so jm-space keeps it in that space.
  func label(_ terminal: SpaceTerminal, space: Space) throws
  /// Types `text` then Enter in the terminal, e.g. a `cd` in a shell.
  func send(_ terminal: SpaceTerminal, _ text: String) throws
  /// Ends the agent of the terminal with `/exit`, then runs `command` in the shell it leaves.
  func restart(_ terminal: SpaceTerminal, with command: String) throws
  /// Returns the id of the Herdr space standing for `space`, nil without one or without the Herdr app.
  func herdrSpace(of space: Space) -> String?
  /// Renames the Herdr space `id` to `name`.
  func renameHerdrSpace(_ id: String, to name: String) throws
  /// Closes the Herdr space `id` with its tabs and terminals, without asking.
  func closeHerdrSpace(_ id: String) throws
}

extension SpaceTerminals {
  /// Sends a shell in the terminal to `directory`, or restarts its agent there when idle with a known session. Returns
  /// false for an agent left to restart by hand.
  func relocate(_ terminal: SpaceTerminal, to directory: String) throws -> Bool {
    guard !terminal.agent.isEmpty else {
      try send(terminal, "cd \(Shell.quote(directory))")
      return true
    }
    guard !terminal.isBusy, let command = terminal.resumeCommand(in: directory) else {
      return false
    }
    try restart(terminal, with: command)
    return true
  }
}

/// The terminals through Herdr core's socket; none where Herdr core is missing.
public struct HerdrTerminals: SpaceTerminals {
  public init() {}

  static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "-zsh", "-bash"]
  /// Seconds an agent gets to exit before its restart is given up.
  static let exitTimeout = 15

  /// Returns the agent Herdr core reports, empty for none or for a shell, which it reports as its agent, e.g. `zsh`.
  static func agent(_ reported: String?) -> String {
    guard let reported, !shells.contains(reported) else {
      return ""
    }
    return reported
  }

  public func terminals(of space: Space) throws -> [SpaceTerminal] {
    guard HcSocket.isAvailable else {
      return []
    }
    func list(_ labels: [String: String]) throws -> [SpaceTerminal] {
      return try HcSocket.terminals(labels: labels).map {
        let listed = $0.terminal
        return SpaceTerminal(
          address: listed.address, cwd: listed.cwd ?? "", agent: Self.agent(listed.agent), status: listed.status ?? "",
          session: $0.details.labels?["jm.session"] ?? "")
      }
    }
    let labeled = try list(["jm.space": space.path])
    let inside = try list([:]).filter { $0.cwd == space.path || $0.cwd.hasPrefix(space.path + "/") }
    return labeled + inside.filter { terminal in !labeled.contains { $0.address == terminal.address } }
  }

  public func end(_ terminal: SpaceTerminal) throws {
    try HcSocket.kill(terminal.address)
    try HcSocket.remove(terminal.address)
  }

  public func label(_ terminal: SpaceTerminal, space: Space) throws {
    try HcSocket.label(terminal.address, ["jm.space": space.path])
  }

  public func send(_ terminal: SpaceTerminal, _ text: String) throws {
    try HcSocket.send(terminal.address, text)
  }

  public func restart(_ terminal: SpaceTerminal, with command: String) throws {
    try send(terminal, "/exit")
    for _ in 0..<Self.exitTimeout {
      Thread.sleep(forTimeInterval: 1)
      let program = try HcSocket.terminal(terminal.address).details.foreground?.argv?.first ?? ""
      if Self.shells.contains(URL(fileURLWithPath: program).lastPathComponent) {
        try send(terminal, command)
        return
      }
    }
    throw SpaceStore.Failure(description: "its agent did not exit within \(Self.exitTimeout) seconds")
  }

  public func herdrSpace(of space: Space) -> String? {
    guard HerdrSocket.isAvailable, let window = try? LiveHerdr().layout() else {
      return nil
    }
    let labeled = Set(((try? HcSocket.terminals(labels: ["jm.space": space.path])) ?? []).map(\.address))
    return window.space(of: space, labeled: labeled)?.id
  }

  public func renameHerdrSpace(_ id: String, to name: String) throws {
    try HerdrSocket.run("space.rename", arguments: ["id": id, "name": name])
  }

  public func closeHerdrSpace(_ id: String) throws {
    try HerdrSocket.run("space.close", arguments: ["id": id, "confirmed": true])
  }
}

/// `space rm` and `space restore`: archiving a space to `<root>/.archive/` once its terminals and worktrees are
/// gone (local branches kept), and bringing it back.
/// The answers about the tickets of the spaces one removal removes: once every remaining ticket is left alone
/// (`space rm --keep-tickets`, "Leave them all" up front, or "Leave every remaining ticket"), Done is offered no more.
public final class TicketQuestions: @unchecked Sendable {
  public var leaveAll: Bool

  /// Returns the answers, every ticket left alone when `leaveAll`.
  public init(leaveAll: Bool = false) {
    self.leaveAll = leaveAll
  }

  /// The choices offered for a ticket.
  public static let choices = ["Move it to Done", "Leave it", "Leave every remaining ticket"]
  /// The choices asked once before removing several spaces with tickets.
  public static let upFront = ["Ask for each ticket", "Leave them all"]

  /// Returns the question asked once before removing `spaces`, nil when fewer than two or none has a ticket.
  public static func upFrontQuestion(_ spaces: [Space]) -> String? {
    let tickets = spaces.flatMap(\.tickets)
    guard spaces.count > 1, !tickets.isEmpty else {
      return nil
    }
    return "Move the \(tickets.count) ticket(s) of these spaces to Done? \(tickets.joined(separator: ", "))"
  }
}

public struct SpaceRemoval {
  public var actions: SpaceActions
  public var terminals: SpaceTerminals
  /// The Herdr terminal running the removal, never ended with the others: ending it would end the removal before it
  /// offers Done for the tickets and archives the space.
  public var caller: String?

  /// Returns the removal helper, run by the Herdr terminal `caller` (`$HC_TERMINAL_ID` by default).
  public init(
    actions: SpaceActions, terminals: SpaceTerminals,
    caller: String? = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"]
  ) {
    self.actions = actions
    self.terminals = terminals
    self.caller = caller.flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Removes `space`: its terminals but the `caller` (asking first while an agent is busy), its worktrees (asking about dirty ones),
  /// then offers Done for its tickets, archives its directory and closes its Herdr space with its tabs. With `force`
  /// nothing is asked, once confirmed elsewhere (Herdr's dialog): busy agents are ended, dirty worktrees removed
  /// losing their changes, and the tickets left alone. Returns the archived directory, nil when aborted.
  @discardableResult
  public func remove(_ space: Space, force: Bool = false, tickets: TicketQuestions = TicketQuestions()) throws
    -> String?
  {
    let prompter = actions.prompter
    let herdr = terminals.herdrSpace(of: space)
    let running = try terminals.terminals(of: space).filter { $0.address != caller }
    if !running.isEmpty {
      let busy = running.filter(\.isBusy)
      let list = running.map { "  " + $0.label(in: space) }.joined(separator: "\n")
      let question =
        busy.isEmpty
        ? "End the \(running.count) terminal(s) of \(space.directory)?\n\(list)"
        : "\(busy.count) agent(s) still busy in \(space.directory): end every terminal anyway?\n\(list)"
      guard try force || prompter.confirm(question, default: busy.isEmpty) else {
        return nil
      }
      actions.report("Ending the \(running.count) terminal(s) of \(space.directory)…")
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
    for repository in space.config.repositories {
      let directory = space.path + "/" + repository.path
      guard FileManager.default.fileExists(atPath: directory) else {
        continue
      }
      let status = String(
        decoding: (try? Shell.run("git", ["-C", directory, "status", "--short"])) ?? Data(), as: UTF8.self)
      let dirty = !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      if dirty, !force {
        let choice = try prompter.pickOne(
          "\(repository.path) has uncommitted changes:\n\(Self.uncommitted(status))",
          items: ["Remove it anyway, losing them", "Abort"], preselected: 1)
        guard choice == 0 else {
          return nil
        }
      }
      if SpaceGit.isClone(at: directory) {
        actions.report("Archiving \(repository.path) with the space, a clone")
        continue
      }
      let checkout = SpaceGit.mainCheckout(ofWorktree: directory) ?? Paths.expand(repository.repository)
      actions.report("Removing \(repository.path)…")
      try SpaceGit.git(["worktree", "remove"] + (dirty ? ["--force"] : []) + [directory], in: checkout)
      actions.report("Removed \(repository.path)" + (repository.branch.map { ", keeping \($0)" } ?? ""))
    }
    if !force {
      try offerDone(space, questions: tickets)
    }
    let archive = actions.store.root + "/" + SpaceStore.archiveDirectory
    try FileManager.default.createDirectory(atPath: archive, withIntermediateDirectories: true)
    var target = archive + "/" + space.directory
    var number = 2
    while FileManager.default.fileExists(atPath: target) {
      target = archive + "/" + space.directory + "-\(number)"
      number += 1
    }
    try FileManager.default.moveItem(atPath: space.path, toPath: target)
    try ISO8601DateFormatter().string(from: Date()).write(
      toFile: target + "/" + SpaceMaintenance.archivedAtFile, atomically: true, encoding: .utf8)
    actions.report("Archived \(space.directory) to \(Paths.abbreviate(target))")
    SpacesHistory(root: actions.store.root, report: actions.report).commit("rm \(space.directory)")
    if let herdr {
      do {
        try terminals.closeHerdrSpace(herdr)
        actions.report("Closed its Herdr space")
      } catch {
        actions.report("Could not close its Herdr space: \(error)")
      }
    }
    return target
  }

  /// Most uncommitted files a question about a dirty worktree lists.
  static let uncommittedShown = 20

  /// Returns the `git status --short` lines of `status` to show, the first `uncommittedShown` then how many more.
  static func uncommitted(_ status: String) -> String {
    let lines = status.split(separator: "\n", omittingEmptySubsequences: true).map { "  " + $0 }
    let more = lines.count - uncommittedShown
    return (lines.prefix(uncommittedShown) + (more > 0 ? ["  … \(more) more"] : [])).joined(separator: "\n")
  }

  /// Returns the spaces `space rm --pick` offers, the dated ones in the order of `spaces`, and the closable ones among
  /// them (see `SpaceStatus.closable`) to preselect.
  public static func offered(_ spaces: [Space], settings: SpacesSettings, now: Date = Date()) -> (
    spaces: [Space], preselected: Set<Int>
  ) {
    let dated = spaces.filter { $0.kind != .undated }
    let closable = Set(SpaceStatus.closable(dated, settings: settings, now: now).map(\.path))
    return (dated, Set(dated.indices.filter { closable.contains(dated[$0].path) }))
  }

  /// Removes each of `spaces` like `remove(_:force:)`, a space kept (aborted, cancelled or failing) not stopping the
  /// others. Returns the archived directories and the directories of the spaces kept.
  public func remove(_ spaces: [Space], force: Bool, tickets: TicketQuestions = TicketQuestions()) -> (
    archived: [String], failed: [String]
  ) {
    var archived: [String] = []
    var failed: [String] = []
    for space in spaces {
      actions.report("Removing \(space.directory)…")
      do {
        if let target = try remove(space, force: force, tickets: tickets) {
          archived.append(target)
        } else {
          actions.report("Kept \(space.directory)")
          failed.append(space.directory)
        }
      } catch {
        actions.report("Could not remove \(space.directory): \(error)")
        failed.append(space.directory)
      }
    }
    return (archived, failed)
  }

  /// A ticket of a space about to be removed, not done as its tracker has it now.
  struct OpenTicket {
    var key: String
    var tracker: String?
    /// Its link and title, e.g. `https://…/PLT-1 “Fix the login”`.
    var name: String
    /// Its status, e.g. `In Progress`, empty when unknown.
    var status: String
    /// The other spaces holding it.
    var holders: [String]
  }

  /// Returns the tickets of `space` the sync has not seen done and its tracker does not have done, reporting those it
  /// has done since; none without a tracker.
  func openTickets(_ space: Space) -> [OpenTicket] {
    guard let tracking = actions.tracking else {
      return []
    }
    let others = actions.store.list().filter { $0.path != space.path }
    let done = Set(space.config.tasks.filter { $0.done == true }.map(\.key))
    return space.tickets.filter { !done.contains($0) }.compactMap { ticket in
      let recorded = space.config.tasks.first { $0.key == ticket }
      let tracker = recorded?.tracker
      let link = tracking.link(ticket, tracker: tracker)
      let current = try? tracking.trackers.tracker(tracker).task(ticket)
      let title = (current?.title ?? recorded?.title).flatMap { $0.isEmpty ? nil : " “\($0)”" } ?? ""
      if let current, current.stage == .done {
        actions.report("\(link)\(title) is already \(current.status.isEmpty ? "done" : current.status)")
        return nil
      }
      return OpenTicket(
        key: ticket, tracker: tracker, name: link + title, status: current?.status ?? recorded?.status ?? "",
        holders: others.filter { $0.tickets.contains(ticket) }.map(\.directory))
    }
  }

  /// The choices asked about each open ticket before removing its space, see `askAboutOpenTickets`.
  public static let openTicketChoices = ["Move it to Done", "Remove the space anyway, leaving it open", "Abort"]

  /// Asks about each open ticket of `space` before removing it, as `space rm` does about its open PRs: move it to Done,
  /// remove anyway leaving it open, or abort. Returns false when aborted; the removal then asks nothing more about
  /// them (`TicketQuestions(leaveAll: true)`).
  public func askAboutOpenTickets(_ space: Space) throws -> Bool {
    for ticket in openTickets(space) {
      let status = ticket.status.isEmpty ? "still open" : ticket.status
      let also = ticket.holders.isEmpty ? "" : " (also in \(ticket.holders.joined(separator: ", ")))"
      let choice = try actions.prompter.pickOne(
        "\(ticket.name) is \(status)\(also)", items: Self.openTicketChoices, preselected: ticket.holders.isEmpty ? 0 : 1
      )
      switch choice {
      case 0: try moveToDone(ticket)
      case 1: continue
      default: return false
      }
    }
    return true
  }

  /// Offers Done for each ticket of `space` the sync has not seen done, saying which other spaces hold it, unless every
  /// remaining ticket is left alone (`questions`).
  func offerDone(_ space: Space, questions: TicketQuestions = TicketQuestions()) throws {
    guard !questions.leaveAll else {
      return
    }
    for ticket in openTickets(space) {
      guard !questions.leaveAll else {
        return
      }
      let also = ticket.holders.isEmpty ? "" : " (also in \(ticket.holders.joined(separator: ", ")))"
      let choice = try actions.prompter.pickOne(
        "Move \(ticket.name) to Done?\(also)", items: TicketQuestions.choices,
        preselected: ticket.holders.isEmpty ? 0 : 1)
      if choice == 2 {
        questions.leaveAll = true
      }
      if choice == 0 {
        try moveToDone(ticket)
      }
    }
  }

  /// Moves `ticket` to Done, reporting a failure rather than stopping the removal; a question of the move cancelled
  /// (e.g. a field it needs) stops it.
  private func moveToDone(_ ticket: OpenTicket) throws {
    guard let tracking = actions.tracking else {
      return
    }
    let link = tracking.link(ticket.key, tracker: ticket.tracker)
    do {
      if try !tracking.move(ticket.key, tracker: ticket.tracker, from: nil, to: .done, preferred: "Done") {
        actions.report("\(link) is already done")
      }
    } catch let cancelled as PromptCancelled {
      throw cancelled
    } catch {
      actions.report("Could not move \(link) to Done: \(error)")
    }
  }

  /// Moves the archived `space` back, recreating its worktrees on their kept branches. Returns the space.
  public func restore(_ space: Space) throws -> Space {
    _ = try actions.store.loadChecked(space.path)
    let target = actions.store.root + "/" + space.directory
    guard !FileManager.default.fileExists(atPath: target) else {
      throw SpaceStore.Failure(description: "\(Paths.abbreviate(target)) already exists")
    }
    try FileManager.default.moveItem(atPath: space.path, toPath: target)
    try? FileManager.default.removeItem(atPath: target + "/" + SpaceMaintenance.archivedAtFile)
    var failures: [String] = []
    for repository in space.config.repositories {
      let directory = target + "/" + repository.path
      let checkout = Paths.expand(repository.repository)
      if SpaceGit.isClone(at: directory) {
        continue
      }
      do {
        guard let branch = repository.branch else {
          failures.append("\(repository.path): no branch recorded")
          continue
        }
        try SpaceGit.addWorktree(repository: checkout, path: directory, branch: branch)
        actions.report("Restored \(repository.path)")
      } catch {
        failures.append("\(repository.path): \(error)")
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
