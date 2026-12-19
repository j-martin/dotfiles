import Foundation

extension SpaceCLI {
  /// Runs `space snooze [space] [--until <YYYY-MM-DD>]`: snoozes the space (the current one by default) until a review
  /// of its PRs, its tickets changing or the day, see `SpaceSnooze`, closes its Herdr space and prints its path.
  static func snooze(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    recordSessions([space], store: store)
    let snoozed = try SpaceSnoozes.snooze(space, until: arguments.value("until"), store: store)
    if HerdrSocket.isAvailable {
      let herdr = LiveHerdr()
      if let shown = try herdr.layout().space(of: snoozed, labeled: []) {
        try herdr.close(shown.id)
      }
    }
    printError(
      "Snoozed \(snoozed.displayName) until a review, its tickets changing"
        + (snoozed.config.snoozed?.until.map { " or \($0)" } ?? ""))
    print(snoozed.path)
    return 0
  }

  /// Runs `space wake [space] [--pending] [--json] [--ack]`: wakes the space (the current one by default) by hand,
  /// or with `--pending` prints spaces woken by sync not yet acknowledged.
  static func wake(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    if arguments.flag("pending") {
      return try woken(arguments, settings: settings)
    }
    let woken = try SpaceSnoozes.wake(
      try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter), store: SpaceStore(root: settings.root)
    )
    printError("Woke \(woken.displayName)")
    print(woken.path)
    return 0
  }

  /// Runs `space woken [--json] [--ack]`: prints the spaces the sync woke, not reported yet, earliest first, each
  /// with why (`--json`: an array of path, name, reason, links and at); `--ack` forgets them once printed.
  static func woken(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let spaces = SpaceSnoozes.woken(in: store)
    if arguments.flag("json") {
      let rows = spaces.map { space -> [String: Any] in
        [
          "path": space.path, "name": space.displayName, "reason": space.config.woke?.reason ?? "",
          "links": space.config.woke?.links ?? [],
          "at": space.config.woke.map { ISO8601DateFormatter().string(from: $0.at) } ?? "",
        ]
      }
      let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
      print(String(decoding: data, as: UTF8.self))
    } else {
      for space in spaces {
        print(
          ([space.displayName, space.config.woke?.reason ?? ""] + (space.config.woke?.links ?? [])).joined(
            separator: "\t"))
      }
    }
    if arguments.flag("ack") {
      for space in spaces {
        try SpaceSnoozes.acknowledge(space, store: store)
      }
    }
    return 0
  }

  /// Returns the space named by the first argument, else the current one.
  static func givenOrCurrentSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Space
  {
    guard let given = arguments.positionals.first else {
      return try currentSpace(arguments, settings: settings, prompter: prompter)
    }
    guard let found = SpaceStore(root: settings.root).find(given) else {
      throw SpaceStore.Failure(description: "No space \(given) in \(settings.root)")
    }
    return found
  }
}
