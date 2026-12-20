import Foundation

/// `space adopt`: moves running terminals into the Herdr space of a space, still running, and labels them
/// `jm.space=<space>`, so they stay there whatever their directory: into a tab, else a new tab of its Herdr space, else a
/// new Herdr space named after it. What jm-space moves to a space with. Herdr has no command for it, so each terminal
/// is parked (no pane, its `herdr.space`/`herdr.tab` labels dropped), then given a pane where it goes: the first one
/// as a new tab of the shown Herdr space (`terminal.keep`), or labeled with ids Herdr adopts as a new Herdr space, the
/// others stacked below it in their order.
public struct SpaceAdopt {
  /// Where the terminals went: the Herdr space and tab, and whether the Herdr space was opened for them.
  public struct Result: Encodable, Equatable, Sendable {
    public var space: String
    public var tab: String
    public var opened: Bool
  }

  /// How long a terminal may take to park or show, in seconds.
  static let timeout: TimeInterval = 10

  /// Returns the Herdr space of `space` for `moving`: the one `HerdrWindow.space(of:labeled:)` finds from the
  /// terminals `labeled` with it, the ones moving not counting, as they may carry its label where they are now.
  public static func target(in window: HerdrWindow, of space: Space, labeled: Set<String>, moving: [String])
    -> HerdrWindow.HerdrSpace?
  {
    return window.space(of: space, labeled: labeled.subtracting(moving))
  }

  /// Returns a fresh Herdr id with `prefix`, e.g. `sp` for a space, like the ones Herdr makes.
  static func freshId(_ prefix: String) -> String {
    return prefix + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
  }

  /// Returns the adopter.
  public init() {}

  /// Moves `terminals` into the tab `tab`, else a new tab of the Herdr space of `space` (opened, named after it, when
  /// there is none) named `name` ("" giving it its number), shows the first one, and labels them with the space.
  /// `herdrSpace` names its Herdr space when known, e.g. from `space plan`.
  public func adopt(
    _ terminals: [String], into space: Space, tab: String? = nil, name: String? = nil, herdrSpace: String? = nil
  ) throws -> Result {
    guard let first = terminals.first else {
      throw SpaceStore.Failure(description: "space adopt needs terminals")
    }
    let herdr = LiveHerdr()
    let labeled = Set(try HcSocket.terminals(labels: ["jm.space": space.path]).map(\.address))
    let window = try herdr.layout()
    let shown =
      tab != nil
      ? nil
      : window.spaces.first { $0.id == herdrSpace && $0.machine == nil }
        ?? Self.target(in: window, of: space, labeled: labeled, moving: terminals)
    var places: [String: [String: String]] = [:]
    for terminal in terminals {
      places[terminal] = Self.herdrPlace(try HcSocket.terminal(terminal).details.labels ?? [:])
    }
    do {
      for terminal in terminals {
        try HerdrSocket.run("terminal.park", arguments: ["terminal": terminal])
      }
      // Parking drops the labels once the core replies; placing earlier would be undone.
      for terminal in terminals {
        try wait(for: "\(terminal) to park") {
          (try HcSocket.terminal(terminal).details.labels?["herdr.space"] ?? "").isEmpty ? true : nil
        }
      }
      var rest = terminals
      if let tab {
        try HerdrSocket.run("tab.select", arguments: ["id": tab])
        if let last = try herdr.layout().spaces.flatMap(\.tabs).first(where: { $0.id == tab })?.terminals.last?.pane {
          try HerdrSocket.run("pane.focus", arguments: ["pane": last])
        }
      } else {
        rest.removeFirst()
        if let shown {
          try HerdrSocket.run("space.select", arguments: ["id": shown.id])
          try HerdrSocket.run("terminal.keep", arguments: ["terminal": first])
        } else {
          try HcSocket.label(first, ["herdr.space": Self.freshId("sp"), "herdr.tab": Self.freshId("tb")])
        }
        let placed = try place(of: first)
        try HerdrSocket.run("tab.select", arguments: ["id": placed.tab])
        try HerdrSocket.run("pane.focus", arguments: ["terminal": first])
      }
      for terminal in rest {
        try HerdrSocket.run("terminal.keep", arguments: ["terminal": terminal, "place": "down"])
        _ = try place(of: terminal)
      }
      let placed = try place(of: first)
      let opened = tab == nil && shown == nil
      if tab == nil {
        try HerdrSocket.run("tab.rename", arguments: ["id": placed.tab, "name": name ?? ""])
      }
      if opened {
        try HerdrSocket.run("space.rename", arguments: ["id": placed.space, "name": space.displayName])
      }
      for terminal in terminals {
        try HcSocket.label(terminal, ["jm.space": space.path])
      }
      return Result(space: placed.space, tab: placed.tab, opened: opened)
    } catch {
      Self.putBack(places)
      throw error
    }
  }

  /// Returns the `herdr.space` and `herdr.tab` labels of `labels`, what tells Herdr where a terminal shows; empty
  /// when it lacks one of them.
  static func herdrPlace(_ labels: [String: String]) -> [String: String] {
    guard let space = labels["herdr.space"], !space.isEmpty, let tab = labels["herdr.tab"], !tab.isEmpty else {
      return [:]
    }
    return ["herdr.space": space, "herdr.tab": tab]
  }

  /// Puts the terminals of a move that failed back where they showed before (`places`, their `herdr.space` and
  /// `herdr.tab` labels), those left parked (shown nowhere, without a `herdr.space` label), rather than leaving them
  /// running without a pane; a terminal it cannot put back is reported.
  private static func putBack(_ places: [String: [String: String]]) {
    let shown = (try? LiveHerdr().layout()).map { window in
      Set(window.spaces.flatMap(\.tabs).flatMap(\.terminals).map(\.terminal))
    }
    for (terminal, place) in places.sorted(by: { $0.key < $1.key }) where !place.isEmpty {
      do {
        let labels = try HcSocket.terminal(terminal).details.labels ?? [:]
        guard (labels["herdr.space"] ?? "").isEmpty, shown?.contains(terminal) != true else {
          continue
        }
        try HcSocket.label(terminal, place)
      } catch {
        FileHandle.standardError.write(Data("Could not put \(terminal) back where it was: \(error)\n".utf8))
      }
    }
  }

  /// Returns the Herdr space and tab showing `terminal`, once Herdr shows it.
  private func place(of terminal: String) throws -> (space: String, tab: String) {
    return try wait(for: "\(terminal) to show") { try LiveHerdr().layout().place(of: terminal) }
  }

  /// Returns what `check` returns once not nil, checking every 100 ms, throwing after `timeout`.
  private func wait<T>(for what: String, _ check: () throws -> T?) throws -> T {
    let deadline = Date().addingTimeInterval(Self.timeout)
    while Date() < deadline {
      if let value = try check() {
        return value
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
    throw SpaceStore.Failure(description: "Timed out waiting for \(what)")
  }
}

extension HerdrWindow {
  /// Returns the Herdr space and tab showing `terminal`, nil when none does.
  public func place(of terminal: String) -> (space: String, tab: String)? {
    for space in spaces {
      for tab in space.tabs where tab.terminals.contains(where: { $0.terminal == terminal }) {
        return (space.id, tab.id)
      }
    }
    return nil
  }
}
