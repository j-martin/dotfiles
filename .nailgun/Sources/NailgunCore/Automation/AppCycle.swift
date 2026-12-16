import Foundation

/// Pure selection logic for cycling through a configured list of apps (`cycleApps` in `hotkeys.yaml`).
public enum AppCycle {
  /// Returns the app to focus or launch next from `names`:
  /// - Only apps that are currently running or installed participate in the cycle (falling back to the last name when
  ///   none is, so the caller can report it missing).
  /// - When one of `frontmostNames` (the frontmost app's localized or display name) is in the available list, advances
  ///   to the next available app, wrapping around (starting it if it is installed but not yet running).
  /// - Otherwise returns the first running available app, else the first installed one.
  public static func next(
    in names: [String], frontmostNames: Set<String>, isRunning: (String) -> Bool, isInstalled: (String) -> Bool
  ) -> String? {
    guard !names.isEmpty else {
      return nil
    }
    let available = names.filter { isRunning($0) || isInstalled($0) }
    guard !available.isEmpty else {
      return names.last
    }
    if let index = available.firstIndex(where: { frontmostNames.contains($0) }) {
      return available[(index + 1) % available.count]
    }
    return available.first(where: isRunning) ?? available[0]
  }
}
