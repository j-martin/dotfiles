import Foundation

/// `space arrange`: lays Herdr out after the spaces of `~/src/spaces`. Every terminal goes to its space (`space plan`:
/// its `jm.space` label, else its folder, else catchall) with `space adopt`, a whole tab keeping its name; the Herdr
/// spaces the moves emptied close; then, for each space without a Herdr space, `prompter` is asked whether to open one
/// (named after it, with a shell in its start folder), remove the space or skip it (see `decide`), every one opened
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

  /// Returns the arranger of the spaces of `store`, telling what it does to `report`, asking `prompter` what to do with
  /// each space without a Herdr space (opening them all without one), removing those it says with `remove` and
  /// resuming the sessions of those it says with `resume`.
  public init(
    store: SpaceStore, report: @escaping (String) -> Void, prompter: Prompter? = nil,
    remove: @escaping (Space) throws -> String? = { _ in nil }, resume: @escaping (Space) throws -> Void = { _ in }
  ) {
    self.store = store
    self.report = report
    self.prompter = prompter
    self.remove = remove
    self.resume = resume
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
    var left = missing.filter { SpaceName.date(of: $0.folder) != nil }.count
    var result: [(space: Space, action: MissingAction)] = []
    for space in missing {
      guard SpaceName.date(of: space.folder) != nil else {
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
    var dated: [(id: String, at: Date, folder: String)] = []
    var undated: [String] = []
    for space in spaces {
      let labeled = Set(labels.filter { $0.value == space.path }.keys)
      guard let shown = window.space(of: space, labeled: labeled),
        !dated.contains(where: { $0.id == shown.id }), !undated.contains(shown.id)
      else {
        continue
      }
      if SpaceName.date(of: space.folder) == nil {
        undated.append(shown.id)
      } else {
        dated.append((shown.id, activity(space) ?? .distantPast, space.folder))
      }
    }
    dated.sort { $0.at != $1.at ? $0.at > $1.at : $0.folder > $1.folder }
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
    let plan = SpacePlan.make(
      layout: try herdr.layout(), facts: try herdr.facts(spaces: spaces.map(\.path)), store: store)
    if plan.moves.contains(where: { $0.to.path == store.root + "/" + SpaceName.catchall }), !dryRun {
      try store.ensureCatchall()
      spaces = store.list()
    }
    var sources = Set<String>()
    for move in plan.moves {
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
    let moved = Set(plan.moves.map(\.to.path))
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
    if plan.moves.isEmpty && missing.isEmpty {
      report("Every terminal is in its space, every space has its Herdr space")
    }
  }

  /// Opens a Herdr space for each of `missing`, removes or skips it, as `decide` says from `prompter`'s answers, every
  /// one opened without a `prompter`; only telling with `dryRun`.
  private func handleMissing(_ missing: [Space], dryRun: Bool, herdr: LiveHerdr) throws {
    if dryRun {
      for space in missing {
        if prompter != nil, SpaceName.date(of: space.folder) != nil {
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
    _ = try herdr.open(space, folder: space.start, argv: [], tabName: nil, window: try herdr.layout())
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
