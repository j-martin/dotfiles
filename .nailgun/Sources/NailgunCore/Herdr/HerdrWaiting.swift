import Foundation

/// The Herdr agents waiting for the user, shown in a big overlay once the computer is left alone a while.
public enum HerdrWaiting {
  /// Returns a line for each live terminal of `terminals` whose agent needs the user (`blocked`): its agent, and its
  /// space and tab, else its folder.
  public static func lines(_ terminals: [HcTerminal]) -> [String] {
    return terminals.filter { $0.state == "live" && $0.status == "blocked" }.map { terminal in
      let place = terminal.location ?? terminal.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath }
      return [terminal.agent ?? terminal.address, place].compactMap { $0 }.joined(separator: " · ")
    }
  }

  /// Returns whether the overlay shows: an agent waits and nothing was typed or clicked for `idleSeconds`, at least
  /// `threshold`.
  public static func shows(waiting: [String], idleSeconds: Double, threshold: Double) -> Bool {
    return !waiting.isEmpty && idleSeconds >= threshold
  }
}
