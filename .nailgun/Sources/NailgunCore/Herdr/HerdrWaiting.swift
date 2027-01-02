import Foundation

/// The Herdr agents waiting for the user, shown in a small corner toast while the user works, or a screen-wide overlay
/// once the computer is left alone a while.
public enum HerdrWaiting {
  /// How the waiting agents are shown.
  public enum Display: Equatable, Sendable {
    /// A small toast in a corner, not taking the focus, while the user works.
    case toast
    /// A screen-wide overlay, once the user left the computer alone.
    case screen

    /// Seconds after it shows during which moving the mouse does not close it, so a toast shown while the mouse
    /// moves is still seen.
    public var grace: TimeInterval {
      switch self {
      case .toast: return 1
      case .screen: return 0
      }
    }

    /// Returns whether an input `shownFor` seconds after the display showed closes it.
    public func closes(shownFor: TimeInterval) -> Bool {
      return shownFor >= grace
    }
  }

  /// Returns a line for each live terminal of `terminals` whose agent needs the user (`blocked`): its agent, and its
  /// space and tab, else its directory.
  public static func lines(_ terminals: [HcTerminal]) -> [String] {
    return terminals.filter { $0.state == "live" && $0.status == "blocked" }.map { terminal in
      let place = terminal.location ?? terminal.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath }
      return [terminal.agent ?? terminal.address, place].compactMap { $0 }.joined(separator: " · ")
    }
  }

  /// Returns the addresses of the live terminals of `terminals` whose agent needs the user (`blocked`).
  public static func blocked(_ terminals: [HcTerminal]) -> Set<String> {
    return Set(terminals.filter { $0.state == "live" && $0.status == "blocked" }.map(\.address))
  }

  /// Returns how the `waiting` agents show: the screen-wide overlay once nothing was typed or clicked for
  /// `idleSeconds`, at least `threshold`; else a toast when an agent waits that was not in a toast or overlay already
  /// (`shown`); else nothing. Nothing either while the user is `busy` picking or dictating, idle as it looks.
  public static func display(
    waiting: [String], shown: Set<String>, idleSeconds: Double, threshold: Double, busy: Bool = false
  ) -> Display? {
    guard !waiting.isEmpty, !busy else {
      return nil
    }
    if idleSeconds >= threshold {
      return .screen
    }
    return Set(waiting).isSubset(of: shown) ? nil : .toast
  }
}
