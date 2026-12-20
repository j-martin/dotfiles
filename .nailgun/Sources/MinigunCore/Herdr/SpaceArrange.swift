import Foundation

/// `space arrange`: lays Herdr out after the spaces of `~/src/spaces`. Every terminal goes to its space (`space plan`:
/// its `jm.space` label, else its directory, else catchall) with `space adopt`, a whole tab keeping its name, except the
/// strays (labeled with a space while their live directory is in another one, or in none), for which `strayPrompter` is
/// asked whether to move them to the space holding their directory, to another space picked or to catchall, archive their
/// labeled space or the one holding their directory (`remove`), or skip them (see `decideStrays`), every one kept without
/// a `strayPrompter`; the Herdr
/// spaces the moves emptied close; then, for each space without a Herdr space, `prompter` is asked whether to open one
/// (named after it, with a shell in its start directory), remove the space or skip it (see `decide`), every one opened
/// without a `prompter`; and each Herdr space of a space is named after it. The Herdr spaces still unmanaged after it
/// (standing for no space, or a second one for a space, see `SpacePlan.unmanaged`) close when empty, else are marked
/// with `warning` before their name, or closed with their terminals with `closeUnmanaged`. Last, the Herdr spaces are
/// ordered latest activity first (see `order`).
public struct SpaceArrange {
  /// What starts the name of a Herdr space still unmanaged.
  public static let warning = "⚠️ "

  public var store: SpaceStore
  public var report: (String) -> Void
  /// Asks what to do with each space without a Herdr space, nil to open them all.
  public var prompter: Prompter?
  /// Removes a space (`space rm`), returning nil when aborted.
  public var remove: (Space) throws -> String?
  /// Reopens the sessions of a space open when its agents last ran (`space resume --last`).
  public var resume: (Space) throws -> Void
  /// Asks what to do with each stray terminal, nil to keep them all in their labeled spaces.
  public var strayPrompter: Prompter?
  /// Whether to ask about each dated space without a Herdr space (`--ask-missing`); else they are skipped, told once
  /// with the flag that asks.
  public var askMissing = false
  /// Restores the archived space whose path was the one given (`space restore`), returning nil when aborted.
  public var restore: (String) throws -> Space? = { _ in nil }
  /// Returns the last lines of the terminal at the address, shown beside the question about a stray; nil without.
  public var screen: (String) -> String? = { SpaceArrange.lastLines(of: $0) }

  /// Returns the arranger of the spaces of `store`, telling what it does to `report`, asking `prompter` what to do with
  /// each space without a Herdr space (opening them all without one), removing those it says with `remove` and
  /// resuming the sessions of those it says with `resume`, and asking `strayPrompter` what to do with each stray
  /// terminal (keeping them all without one).
  public init(
    store: SpaceStore, report: @escaping (String) -> Void, prompter: Prompter? = nil,
    remove: @escaping (Space) throws -> String? = { _ in nil }, resume: @escaping (Space) throws -> Void = { _ in },
    strayPrompter: Prompter? = nil
  ) {
    self.store = store
    self.report = report
    self.prompter = prompter
    self.remove = remove
    self.resume = resume
    self.strayPrompter = strayPrompter
  }

  /// What to do with a stray terminal.
  public enum StrayAction: Equatable, Sendable {
    /// Move it to the space holding its directory, labeled with it.
    case move
    /// Move it to the space at the path, labeled with it; an empty path in `strayChoices` asks which one.
    case other(String)
    /// Keep it in its labeled space: skip it.
    case keep
    /// Move it to catchall, its label cleared.
    case catchall
    /// Archive the space at the path (`space rm`), its labeled one or the one holding its directory.
    case archive(String)
    /// Send the idle shell back to its start directory, its label kept.
    case sendBack
    /// Restore its archived labeled space (`space restore`), its label kept.
    case restore(String)
    /// Close its pane, ending its program.
    case close
    /// Keep it in its labeled space, never asked about again while labeled with it (`SpacePlan.keptLabel`).
    case keepHere
  }

  /// Returns the choices for `stray` and what each does, nil skipping it and every remaining one: first restoring its
  /// archived labeled space, or sending an idle shell back to its start directory in its labeled space; then adopting
  /// its pane into the space holding its directory, when one does, into another space picked, moving it to catchall,
  /// archiving its labeled space (unless archived) or the one holding its directory (dated ones only), closing its pane,
  /// or skipping it.
  public static func strayChoices(_ stray: SpacePlan.Stray) -> [(label: String, action: StrayAction?)] {
    var choices: [(label: String, action: StrayAction?)] = []
    if stray.labelArchived {
      choices.append(("Restore \(stray.label.name) (space restore), keeping it there", .restore(stray.label.path)))
    } else if stray.idleShell, let start = stray.startDirectory, start != stray.cwd,
      start == stray.label.path || start.hasPrefix(stray.label.path + "/")
    {
      choices.append(("Send it back: cd to \(Paths.abbreviate(start))", .sendBack))
    }
    if !stray.labelArchived {
      choices.append(("Keep it in \(stray.label.name), never ask again", .keepHere))
    }
    if let holder = stray.holder {
      choices.append(("Adopt the pane into \(holder.name), which holds its directory", .move))
    }
    choices.append(("Adopt the pane into another space…", .other("")))
    if stray.holder?.name != SpaceName.catchall {
      choices.append(("Move the pane to \(SpaceName.catchall), its label cleared", .catchall))
    }
    for space in (stray.labelArchived ? [] : [stray.label]) + (stray.holder.map { [$0] } ?? [])
    where SpaceName.date(of: (space.path as NSString).lastPathComponent) != nil {
      if !choices.contains(where: { $0.action == .archive(space.path) }) {
        choices.append(("Archive \(space.name) (space rm)", .archive(space.path)))
      }
    }
    choices.append(("Close the pane" + (stray.program.map { ", ending \($0)" } ?? ""), .close))
    choices.append(("Skip: leave it as it is", .keep))
    choices.append(("Skip it and every remaining one", nil))
    return choices
  }

  /// Returns the question asked about `stray`, with how many are `left` to ask about, e.g. `zsh t1 (tab 2) of
  /// PLT-1-x (archived): started in ~/src/spaces/…/api, now in ~/.config (dotfiles)`.
  public static func strayTitle(_ stray: SpacePlan.Stray, left: Int) -> String {
    let what =
      [stray.program, stray.terminal].compactMap { $0 }.joined(separator: " ") + " (tab \(stray.from.tabName))"
    let held = stray.holder.map { "(\($0.name))" } ?? "(in no space)"
    let started = stray.startDirectory.flatMap { $0 == stray.cwd ? nil : "started in \(Paths.abbreviate($0)), " } ?? ""
    return "\(what) of \(stray.label.name)" + (stray.labelArchived ? " (archived)" : "")
      + ": \(started)now in \(Paths.abbreviate(stray.cwd)) \(held)" + (left > 1 ? " (\(left) to go)" : "")
  }

  /// The number of lines of a stray's screen shown beside the question about it.
  static let screenLines = 15

  /// Returns the last `screenLines` lines of the screen of the terminal at `address`, without trailing blank lines;
  /// nil when Herdr cannot read it.
  public static func lastLines(of address: String) -> String? {
    struct Read: Decodable {
      var text: String
    }
    guard let read = try? HcSocket.call("terminal.read", params: ["terminal": address], as: Read.self) else {
      return nil
    }
    return tail(read.text, lines: screenLines)
  }

  /// Returns the last `lines` lines of `text`, without trailing blank lines.
  static func tail(_ text: String, lines: Int) -> String {
    var all = text.components(separatedBy: "\n")
    while let last = all.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
      all.removeLast()
    }
    return all.suffix(lines).joined(separator: "\n")
  }

  /// Returns what to do with each of `strays`, as `ask` answers with the index of one of `strayChoices`, given the
  /// stray and how many are left to ask about, `pickSpace` giving the path of the other space it moves to (nil skips
  /// it); keeping every remaining one stops the asking, and so does a cancelled
  /// prompt (e.g. no terminal to ask), keeping the rest.
  public static func decideStrays(
    _ strays: [SpacePlan.Stray], pickSpace: (SpacePlan.Stray) throws -> String? = { _ in nil },
    ask: (SpacePlan.Stray, Int) throws -> Int
  ) throws -> [(stray: SpacePlan.Stray, action: StrayAction)] {
    var keeping = false
    var result: [(stray: SpacePlan.Stray, action: StrayAction)] = []
    for (index, stray) in strays.enumerated() {
      guard !keeping else {
        result.append((stray, .keep))
        continue
      }
      let choices = strayChoices(stray)
      var action: StrayAction?
      do {
        let answer = try ask(stray, strays.count - index)
        action = choices.indices.contains(answer) ? choices[answer].action : .keep
        if action == .other("") {
          action = try pickSpace(stray).map { .other($0) } ?? .keep
        }
      } catch is PromptCancelled {
        action = nil
      }
      if action == nil {
        keeping = true
      }
      result.append((stray, action ?? .keep))
    }
    return result
  }

  /// Returns `moves` without `terminals`, a move left with none dropped, one left with some no longer whole.
  public static func moves(_ moves: [SpacePlan.Move], without terminals: Set<String>) -> [SpacePlan.Move] {
    return moves.compactMap { move in
      var kept = move
      kept.terminals = move.terminals.filter { !terminals.contains($0) }
      guard !kept.terminals.isEmpty else {
        return nil
      }
      kept.whole = move.whole && kept.terminals.count == move.terminals.count
      return kept
    }
  }

  /// Returns what tells about the dated spaces without a Herdr space `skipped` without asking, with the flags that
  /// open them; nil for none.
  public static func skippedHint(_ skipped: [Space]) -> String? {
    guard !skipped.isEmpty else {
      return nil
    }
    let names = skipped.map(\.displayName)
    let listed = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? ", …" : "")
    return "Left \(skipped.count) space\(skipped.count == 1 ? "" : "s") without a Herdr space (\(listed)): "
      + "space arrange --ask-missing asks about each, --open-missing opens them all"
  }

  /// What to do with a space without a Herdr space.
  public enum MissingAction: Equatable, Sendable {
    case open
    /// Open it, then resume the sessions open when its agents last ran.
    case openResuming
    case remove
    case skip
  }

  /// The choices asked for each space without a Herdr space, in the order `decide` reads the answer.
  public static let missingChoices = [
    "Open it in Herdr", "Remove the space (space rm, archiving it)", "Skip it", "Open it and every remaining one",
    "Skip it and every remaining one",
  ]

  /// The index `decide` reads as opening a space and resuming its sessions, offered by `choices(resumable:)`.
  public static let resumeChoice = missingChoices.count

  /// Returns the choices for a space without a Herdr space with `resumable` sessions open when its agents last ran:
  /// `missingChoices`, and second, when it has some, opening it and resuming them; each choice's index as `decide`
  /// reads it.
  public static func choices(resumable: Int) -> [(label: String, index: Int)] {
    var choices = missingChoices.enumerated().map { (label: $0.element, index: $0.offset) }
    if resumable > 0 {
      choices.insert(
        ("Open it and resume its \(resumable == 1 ? "last session" : "\(resumable) last sessions")", resumeChoice),
        at: 1)
    }
    return choices
  }

  /// Returns what to do with each space of `missing`: an undated one (e.g. `catchall`, `dotfiles`) opened without
  /// asking, the others as `ask` answers with the index of one of `missingChoices`, given the space and how many are
  /// left to ask about; an answer for every remaining one stops the asking, and so does a cancelled prompt, skipping
  /// the rest.
  public static func decide(_ missing: [Space], ask: (Space, Int) throws -> Int) throws -> [(
    space: Space, action: MissingAction
  )] {
    var remaining: MissingAction?
    var left = missing.filter { SpaceName.date(of: $0.directory) != nil }.count
    var result: [(space: Space, action: MissingAction)] = []
    for space in missing {
      guard SpaceName.date(of: space.directory) != nil else {
        result.append((space, .open))
        continue
      }
      defer { left -= 1 }
      if let remaining {
        result.append((space, remaining))
        continue
      }
      let answer: Int
      do {
        answer = try ask(space, left)
      } catch is PromptCancelled {
        remaining = .skip
        result.append((space, .skip))
        continue
      }
      switch answer {
      case 0: result.append((space, .open))
      case resumeChoice: result.append((space, .openResuming))
      case 1: result.append((space, .remove))
      case 3:
        remaining = .open
        result.append((space, .open))
      case 4:
        remaining = .skip
        result.append((space, .skip))
      default: result.append((space, .skip))
      }
    }
    return result
  }

  /// Returns the spaces of `spaces` without a Herdr space in `window`, see `HerdrWindow.space(of:labeled:)`, from the
  /// terminals' `jm.space` `labels`; a snoozed space is left closed.
  public static func missing(_ spaces: [Space], in window: HerdrWindow, labels: [String: String]) -> [Space] {
    return spaces.filter { space in
      space.config.snoozed == nil
        && window.space(of: space, labeled: Set(labels.filter { $0.value == space.path }.keys)) == nil
    }
  }

  /// Returns the Herdr spaces of `sources` left without a terminal in `window`.
  public static func emptied(_ sources: Set<String>, in window: HerdrWindow) -> [String] {
    return window.spaces.filter { sources.contains($0.id) && $0.tabs.allSatisfy(\.terminals.isEmpty) }.map(\.id)
  }

  /// Returns the name of a Herdr space named `name`, `unmanaged` or not: marked with `warning`, else without it.
  public static func marked(_ name: String, unmanaged: Bool) -> String {
    let bare = name.hasPrefix(warning) ? String(name.dropFirst(warning.count)) : name
    return unmanaged ? warning + bare : bare
  }

  /// A Herdr space to rename after the space it stands for.
  public struct Rename: Equatable, Sendable {
    public var id: String
    public var from: String
    public var to: String

    public init(id: String, from: String, to: String) {
      self.id = id
      self.from = from
      self.to = to
    }
  }

  /// Returns the renames giving each Herdr space of `window` standing for one of `spaces` (see
  /// `HerdrWindow.space(of:labeled:)`, from the terminals' `jm.space` `labels`) its space's `displayName`, a Herdr
  /// space standing for several taking the first one's.
  public static func renames(_ spaces: [Space], in window: HerdrWindow, labels: [String: String]) -> [Rename] {
    var seen = Set<String>()
    var renames: [Rename] = []
    for space in spaces {
      let labeled = Set(labels.filter { $0.value == space.path }.keys)
      guard let shown = window.space(of: space, labeled: labeled), seen.insert(shown.id).inserted else {
        continue
      }
      if marked(shown.name, unmanaged: false) != space.displayName {
        renames.append(Rename(id: shown.id, from: shown.name, to: space.displayName))
      }
    }
    return renames
  }

  /// Renames the Herdr spaces of `spaces` after them (see `renames`), telling each to `report`, only telling with
  /// `dryRun`; nothing without the Herdr app.
  public static func followNames(of spaces: [Space], dryRun: Bool = false, report: (String) -> Void) throws {
    guard HerdrSocket.isAvailable else {
      return
    }
    let herdr = LiveHerdr()
    let labels = try herdr.facts(spaces: spaces.map(\.path)).labels
    for rename in renames(spaces, in: try herdr.layout(), labels: labels) {
      guard !dryRun else {
        report("Would rename the Herdr space \(rename.from) to \(rename.to)")
        continue
      }
      try HerdrSocket.run("space.rename", arguments: ["id": rename.id, "name": rename.to])
      report("Renamed the Herdr space \(rename.from) to \(rename.to)")
    }
  }

  /// Returns the ids of this machine's Herdr spaces of `window` in the order `arrange` gives them: those of dated
  /// spaces first, latest `activity` first (see `SpaceStatus.lastActivity(of:)`), then those of undated spaces (e.g.
  /// `dotfiles`, `catchall`), then the others, e.g. unmanaged ones, as they are. Each Herdr space stands for a space
  /// as in `HerdrWindow.space(of:labeled:)`, from the terminals' `jm.space` `labels`.
  public static func order(
    _ spaces: [Space], in window: HerdrWindow, labels: [String: String], activity: (Space) -> Date?
  ) -> [String] {
    var dated: [(id: String, at: Date, directory: String)] = []
    var undated: [String] = []
    for space in spaces {
      let labeled = Set(labels.filter { $0.value == space.path }.keys)
      guard let shown = window.space(of: space, labeled: labeled),
        !dated.contains(where: { $0.id == shown.id }), !undated.contains(shown.id)
      else {
        continue
      }
      if SpaceName.date(of: space.directory) == nil {
        undated.append(shown.id)
      } else {
        dated.append((shown.id, activity(space) ?? .distantPast, space.directory))
      }
    }
    dated.sort { $0.at != $1.at ? $0.at > $1.at : $0.directory > $1.directory }
    let placed = dated.map(\.id) + undated
    let others = window.spaces.filter { $0.machine == nil && !placed.contains($0.id) }.map(\.id)
    return placed + others
  }

  /// Returns the `space.move` calls, as (id, 1-based index), turning the order `current` into `target`, each made
  /// after the ones before it.
  public static func moves(from current: [String], to target: [String]) -> [(id: String, index: Int)] {
    var order = current
    var moves: [(id: String, index: Int)] = []
    for (index, id) in target.enumerated() {
      guard let from = order.firstIndex(of: id), from != index else {
        continue
      }
      order.insert(order.remove(at: from), at: index)
      moves.append((id, index + 1))
    }
    return moves
  }

  /// Orders this machine's Herdr spaces as `order` says, latest activity first, only telling with `dryRun`.
  private func orderHerdrSpaces(dryRun: Bool, herdr: LiveHerdr) throws {
    let spaces = store.list()
    let window = try herdr.layout()
    let target = Self.order(
      spaces, in: window, labels: try herdr.facts(spaces: spaces.map(\.path)).labels,
      activity: SpaceStatus.lastActivity(of:))
    let moves = Self.moves(from: window.spaces.filter { $0.machine == nil }.map(\.id), to: target)
    guard !moves.isEmpty else {
      return
    }
    guard !dryRun else {
      report("Would order the Herdr spaces, the latest activity first")
      return
    }
    for move in moves {
      try HerdrSocket.run("space.move", arguments: ["id": move.id, "index": move.index])
    }
    report("Ordered the Herdr spaces, the latest activity first")
  }

  /// Arranges Herdr, see `SpaceArrange`, only telling what it would do with `dryRun`, unmanaged Herdr spaces closed
  /// with their terminals with `closeUnmanaged`.
  public func arrange(dryRun: Bool = false, closeUnmanaged: Bool = false) throws {
    let herdr = LiveHerdr()
    var spaces = store.list()
    let archivedPaths = Set(store.list(archived: true).map { store.root + "/" + $0.directory })
    let plan = SpacePlan.make(
      layout: try herdr.layout(), facts: try herdr.facts(spaces: spaces.map(\.path), archived: archivedPaths),
      store: store)
    let strays = try decideStrays(plan.strays, dryRun: dryRun).filter { $0.action != .keep }
    let moves = Self.moves(plan.moves, without: Set(strays.map(\.stray.terminal)))
    let catchall = store.root + "/" + SpaceName.catchall
    if moves.contains(where: { $0.to.path == catchall }) || strays.contains(where: { $0.action == .catchall }),
      !dryRun
    {
      try store.ensureCatchall()
      spaces = store.list()
    }
    var sources = Set<String>()
    var archived = Set<String>()
    for (stray, action) in strays {
      let what = "\(stray.terminal) (\(stray.from.tabName))"
      switch action {
      case .archive(let path):
        if archived.insert(path).inserted, let space = store.find(path), try remove(space) != nil {
          report("Archived \(space.displayName)")
        }
        continue
      case .sendBack:
        if let start = stray.startDirectory {
          try HcSocket.send(stray.terminal, "cd " + Shell.quote(start))
          report("Sent \(what) back to \(Paths.abbreviate(start))")
        }
        continue
      case .restore(let path):
        if let space = try restore(path) {
          archived.insert(path)
          report("Restored \(space.displayName), \(what) kept there")
        }
        continue
      case .close:
        try HcSocket.kill(stray.terminal)
        report("Closed \(what)")
        continue
      case .keepHere:
        try HcSocket.label(stray.terminal, [SpacePlan.keptLabel: stray.label.path])
        report("Kept \(what) in \(stray.label.name), never asked about again")
        continue
      default:
        break
      }
      if let source = try move(stray, action: action, herdr: herdr) {
        sources.insert(source)
      }
    }
    if !archived.isEmpty {
      spaces = store.list()
    }
    for move in moves {
      let what = "\(move.terminals.joined(separator: " ")) (\(move.from.tabName)) to \(move.to.name)"
      guard !dryRun else {
        report("Would move " + what)
        continue
      }
      guard let target = store.find(move.to.path) else {
        report("Not moving \(what): no space there")
        continue
      }
      let shown = try herdr.layout()
      guard move.terminals.allSatisfy({ shown.place(of: $0) != nil }) else {
        report("Not moving \(what): it moved meanwhile")
        continue
      }
      let named = !move.from.tabName.allSatisfy(\.isNumber)
      try SpaceAdopt().adopt(
        move.terminals, into: target, name: move.whole && named ? move.from.tabName : "",
        herdrSpace: move.to.herdrSpace)
      sources.insert(move.from.space)
      report("Moved " + what)
    }
    for item in plan.ambiguous {
      report(
        "Left \(item.terminal) (\(item.from.tabName)): several spaces hold it, "
          + item.candidates.joined(separator: ", "))
    }
    for id in Self.emptied(sources, in: try herdr.layout()) {
      try HerdrSocket.run("space.close", arguments: ["id": id, "confirmed": true])
    }
    let moved = Set(moves.map(\.to.path))
    let missing = Self.missing(
      spaces, in: try herdr.layout(), labels: try herdr.facts(spaces: spaces.map(\.path)).labels
    ).filter { !dryRun || !moved.contains($0.path) }
    try handleMissing(missing, dryRun: dryRun, herdr: herdr)
    try Self.followNames(of: spaces, dryRun: dryRun, report: report)
    try tidyUnmanaged(dryRun: dryRun, closeUnmanaged: closeUnmanaged, herdr: herdr)
    try orderHerdrSpaces(dryRun: dryRun, herdr: herdr)
    if !dryRun, let caller = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"], !caller.isEmpty {
      try? herdr.focus(terminal: caller)
    }
    if moves.isEmpty && strays.isEmpty && missing.isEmpty {
      report("Every terminal is in its space, every space has its Herdr space")
    }
  }

  /// Asks `strayPrompter` which space `stray` moves to: every space, the one holding its directory first; nil when
  /// cancelled.
  private func pickSpace(for stray: SpacePlan.Stray) throws -> String? {
    guard let strayPrompter else {
      return nil
    }
    let spaces = store.list().filter { $0.path != stray.label.path }
    let ordered = spaces.filter { $0.path == stray.holder?.path } + spaces.filter { $0.path != stray.holder?.path }
    guard !ordered.isEmpty else {
      return nil
    }
    do {
      return ordered[try strayPrompter.pickOne("Move \(stray.terminal) to", items: ordered.map(\.displayName))].path
    } catch is PromptCancelled {
      return nil
    }
  }

  /// Returns what to do with each of `strays`, as `decideStrays` says from `strayPrompter`'s answers, all kept without
  /// one, each kept one told; only telling it would ask with `dryRun`.
  private func decideStrays(_ strays: [SpacePlan.Stray], dryRun: Bool) throws
    -> [(stray: SpacePlan.Stray, action: StrayAction)]
  {
    guard !dryRun, let strayPrompter else {
      for stray in strays {
        let title = Self.strayTitle(stray, left: 0)
        if !dryRun {
          report("Kept stray terminal \(title)")
        } else if strayPrompter != nil {
          report("Would ask about stray terminal \(title)")
        } else {
          report("Would keep stray terminal \(title)")
        }
      }
      return strays.map { ($0, .keep) }
    }
    let decided = try Self.decideStrays(
      strays, pickSpace: { try pickSpace(for: $0) },
      ask: { stray, left in
        let items = Self.strayChoices(stray).map(\.label)
        guard let screen = screen(stray.terminal) else {
          return try strayPrompter.pickOne(Self.strayTitle(stray, left: left), items: items, preselected: 0)
        }
        return try strayPrompter.pickOne(
          Self.strayTitle(stray, left: left), items: items,
          details: PickerDetails(items.map { _ in PickerDetails.Entry(text: screen) }))
      })
    for (stray, action) in decided where action == .keep {
      report("Kept \(stray.terminal) (\(stray.from.tabName)) in \(stray.label.name)")
    }
    return decided
  }

  /// Moves `stray` as `action` says, to the space holding its directory, another space or to catchall, its label cleared there, only
  /// relabeling it when its Herdr space already shows it; returns the Herdr space it left, nil when it stayed.
  private func move(_ stray: SpacePlan.Stray, action: StrayAction, herdr: LiveHerdr) throws -> String? {
    let path: String?
    switch action {
    case .move: path = stray.holder?.path
    case .other(let other): path = other
    default: path = store.root + "/" + SpaceName.catchall
    }
    let what = "\(stray.terminal) (\(stray.from.tabName))"
    guard let path, let target = store.find(path) else {
      report("Not moving \(what): no space there")
      return nil
    }
    let shown = try herdr.layout()
    guard let place = shown.place(of: stray.terminal) else {
      report("Not moving \(what): it moved meanwhile")
      return nil
    }
    let labeled = Set(try HcSocket.terminals(labels: ["jm.space": target.path]).map(\.address))
    let left: String?
    if SpaceAdopt.target(in: shown, of: target, labeled: labeled, moving: [stray.terminal])?.id == place.space {
      try HcSocket.label(stray.terminal, ["jm.space": target.path])
      left = nil
    } else {
      let alone = shown.tabTerminals(of: stray.terminal).count == 1
      let named = !stray.from.tabName.allSatisfy(\.isNumber)
      _ = try SpaceAdopt().adopt(
        [stray.terminal], into: target, name: alone && named ? stray.from.tabName : "",
        herdrSpace: action == .move ? stray.holder?.herdrSpace : nil)
      left = place.space
    }
    if action == .catchall {
      try HcSocket.label(stray.terminal, ["jm.space": ""])
    }
    report("Moved stray \(what) to \(target.displayName)" + (action == .catchall ? ", its label cleared" : ""))
    return left
  }

  /// Opens a Herdr space for each of `missing`, removes or skips it, as `decide` says from `prompter`'s answers, every
  /// one opened without a `prompter`; only telling with `dryRun`.
  private func handleMissing(_ all: [Space], dryRun: Bool, herdr: LiveHerdr) throws {
    let skipped = prompter != nil && !askMissing ? all.filter { SpaceName.date(of: $0.directory) != nil } : []
    if let hint = Self.skippedHint(skipped) {
      report(hint)
    }
    let missing = all.filter { space in !skipped.contains { $0.path == space.path } }
    if dryRun {
      for space in missing {
        if prompter != nil, SpaceName.date(of: space.directory) != nil {
          report("Would ask what to do with \(space.displayName), which has no Herdr space")
        } else {
          report("Would open the Herdr space \(space.displayName)")
        }
      }
      return
    }
    guard let prompter else {
      for space in missing {
        try open(space, herdr: herdr)
      }
      return
    }
    let decided = try Self.decide(missing) { space, left in
      let choices = Self.choices(resumable: space.config.sessions.filter(\.open).count)
      return choices[
        try prompter.pickOne(
          "\(space.displayName) has no Herdr space" + (left > 1 ? " (\(left) to go)" : ""),
          items: choices.map(\.label), preselected: 0)
      ].index
    }
    for (space, action) in decided {
      switch action {
      case .open:
        try open(space, herdr: herdr)
      case .openResuming:
        try open(space, herdr: herdr)
        do {
          try resume(space)
        } catch {
          report("Could not resume the sessions of \(space.displayName): \(error)")
        }
      case .remove:
        if try remove(space) == nil {
          report("Kept \(space.displayName): its removal was aborted")
        }
      case .skip:
        report("Skipped \(space.displayName): no Herdr space")
      }
    }
  }

  private func open(_ space: Space, herdr: LiveHerdr) throws {
    _ = try herdr.open(space, directory: space.start, argv: [], tabName: nil, window: try herdr.layout())
    report("Opened the Herdr space \(space.displayName)")
  }

  /// Closes the unmanaged Herdr spaces left empty, all of them with `closeUnmanaged`, and marks the others with
  /// `warning`, taking it off the managed ones.
  private func tidyUnmanaged(dryRun: Bool, closeUnmanaged: Bool, herdr: LiveHerdr) throws {
    let window = try herdr.layout()
    let plan = SpacePlan.make(
      layout: window, facts: try herdr.facts(spaces: store.list().map(\.path)), store: store)
    let unmanaged = Set(plan.unmanaged)
    let moving = Set(plan.moves.flatMap(\.terminals))
    for space in window.spaces where space.machine == nil {
      let bare = Self.marked(space.name, unmanaged: false)
      guard unmanaged.contains(space.id) else {
        if bare != space.name, !dryRun {
          try HerdrSocket.run("space.rename", arguments: ["id": space.id, "name": bare])
        }
        continue
      }
      let count = space.tabs.flatMap(\.terminals).filter { !moving.contains($0.terminal) }.count
      if count == 0 || closeUnmanaged {
        let what = "the unmanaged Herdr space \(bare)" + (count == 0 ? ", empty" : ", with its \(count) terminal(s)")
        if dryRun {
          report("Would close " + what)
        } else {
          try HerdrSocket.run("space.close", arguments: ["id": space.id, "confirmed": true])
          report("Closed " + what)
        }
        continue
      }
      report(
        "\(Self.warning)\(bare) is no space's Herdr space: \(count) terminal(s) stay (--close-unmanaged closes it)")
      let name = Self.marked(space.name, unmanaged: true)
      if name != space.name, !dryRun {
        try HerdrSocket.run("space.rename", arguments: ["id": space.id, "name": name])
      }
    }
  }
}
