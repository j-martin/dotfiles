import Foundation

/// An app, or another result of the launcher, e.g. a System Settings pane, opened by its `path`.
public struct LauncherApp: Equatable, Sendable {
  public var name: String
  public var path: String

  public init(name: String, path: String) {
    self.name = name
    self.path = path
  }
}

/// The ranking of the launcher's results.
public enum Launcher {
  /// Returns the `apps` matching `query`, best first: the exact name, a name prefix, a word prefix, a substring, then
  /// letters in order like an acronym (`vsc` for Visual Studio Code); ties go to the frecency of their path, then the
  /// name. An empty query lists every app by frecency.
  public static func rank(_ apps: [LauncherApp], query: String, frecency: Frecency, now: Date) -> [LauncherApp] {
    let query = query.trimmingCharacters(in: .whitespaces).lowercased()
    let scored = apps.compactMap { app -> (app: LauncherApp, match: Int, frecency: Double)? in
      guard let match = match(app.name.lowercased(), query: query) else {
        return nil
      }
      return (app, match, frecency.score(app.path, now: now))
    }
    return scored.sorted { left, right in
      if left.match != right.match {
        return left.match > right.match
      }
      if left.frecency != right.frecency {
        return left.frecency > right.frecency
      }
      return left.app.name.localizedStandardCompare(right.app.name) == .orderedAscending
    }.map(\.app)
  }

  /// Returns how well `name` matches `query`, both lowercase, higher being better, nil when it does not.
  static func match(_ name: String, query: String) -> Int? {
    if query.isEmpty {
      return 0
    }
    if name == query {
      return 5
    }
    if name.hasPrefix(query) {
      return 4
    }
    let words = name.split { !$0.isLetter && !$0.isNumber }
    if words.contains(where: { $0.hasPrefix(query) }) {
      return 3
    }
    if name.contains(query) {
      return 2
    }
    var remaining = Substring(query)
    for character in name where character == remaining.first {
      remaining = remaining.dropFirst()
    }
    return remaining.isEmpty ? 1 : nil
  }
}
