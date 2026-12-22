import Foundation
import NailgunFoundation

/// Where a path is among the spaces of `~/src/spaces`, for Herdr.
public struct HerdrSpaceMatch: Equatable, Sendable {
  public var space: Space
  /// The path through the space directory, e.g. `<space>/contexts/notes/x.md` for a file of a `contexts/` directory.
  public var path: String
  /// The directories whose terminals belong to the space: its directory, its `root:` and the targets of its `contexts/` links.
  public var directories: [String]
  /// The Herdr space showing the space, nil when none does.
  public var herdr: HerdrSpace?

  /// Returns a match.
  public init(space: Space, path: String, directories: [String], herdr: HerdrSpace?) {
    self.space = space
    self.path = path
    self.directories = directories
    self.herdr = herdr
  }

  /// Returns whether a terminal in `directory` belongs to the space.
  public func holds(_ directory: String?) -> Bool {
    return directories.contains { HerdrFinder.isUnder(directory, directory: $0) }
  }

  /// Returns the path to reference from a terminal in `cwd`: through the space directory when the terminal is in it, so
  /// the space root's agent reads `@infra/x.go`, else the path as the editor gave it.
  public func referencePath(_ path: String, cwd: String?) -> String {
    return HerdrFinder.isUnder(cwd, directory: space.path) ? self.path : path
  }
}

/// Matches paths to their space and spaces to their Herdr space.
public enum HerdrSpaceFinder {
  /// Returns the Herdr space of this machine showing `space`: the one opened on its directory, else the one named after it.
  public static func herdrSpace(of space: Space, in layout: HerdrLayout?) -> HerdrSpace? {
    let local = (layout?.spaces ?? []).filter { $0.machine == nil }
    return local.first { $0.directory == space.path } ?? local.first { $0.name == space.displayName }
  }

  /// Returns, of the spaces holding a path (`which` matches), the one shown in Herdr, else the first. `directories` gives
  /// the directories of a space, see `HerdrSpaceMatch.directories`.
  public static func pick(
    _ matches: [SpaceStore.Match], layout: HerdrLayout?, directories: (Space) -> [String]
  ) -> HerdrSpaceMatch? {
    let found = matches.map { match in
      HerdrSpaceMatch(
        space: match.space, path: match.path, directories: directories(match.space),
        herdr: herdrSpace(of: match.space, in: layout))
    }
    return found.first { $0.herdr?.active == true } ?? found.first
  }

  /// Returns the space of the agent in `terminal`, among `spaces`: the one its `jm.space` `label` names, else the one
  /// whose Herdr space shows the terminal, else the one `which` finds holding its `cwd`, else nil.
  public static func agentSpace(
    terminal: String, label: String?, cwd: String?, spaces: [Space], layout: HerdrLayout?,
    which: (String) -> [SpaceStore.Match]
  ) -> Space? {
    if let label, let labeled = spaces.first(where: { $0.path == label }) {
      return labeled
    }
    let shown = spaces.first { space in
      herdrSpace(of: space, in: layout)?.tabs.contains { $0.terminals.contains { $0.terminal == terminal } } == true
    }
    if let shown {
      return shown
    }
    return cwd.flatMap { which($0).first?.space }
  }

  /// Returns the space holding `path` in `store`, a `root:` of the home directory not counting (see `SpaceStore.which`).
  public static func find(_ path: String, store: SpaceStore, layout: HerdrLayout?) -> HerdrSpaceMatch? {
    return pick(store.which(path, homeRoot: false), layout: layout) { store.directories(of: $0, homeRoot: false) }
  }

  /// Infers the space (and optionally the specific repository directory inside it) from non-file app context such as a
  /// browser URL (GitHub PR, Jira ticket, Slack thread / context URL, or GitHub repository), window title, or selected
  /// text. Prefers a matching space currently active in `layout`.
  public static func infer(
    url: String?, title: String? = nil, text: String? = nil, spaces: [Space], layout: HerdrLayout?,
    directories: (Space) -> [String] = { [$0.path] }
  ) -> HerdrSpaceMatch? {
    let trimmedURL = url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !trimmedURL.isEmpty {
      if let reference = SpaceReview.reference(trimmedURL) {
        let matched = spaces.filter { space in
          space.config.prs.contains { SpaceReview.reference($0.url)?.isSamePullRequest(as: reference) == true }
        }
        if let chosen = chooseBest(matched, layout: layout) {
          return match(chosen, query: trimmedURL, layout: layout, directories: directories)
        }
      }
      if let ticket = SpaceIntake.ticket(of: trimmedURL) {
        let needle = ticket.lowercased()
        let matched = spaces.filter { space in space.tickets.contains { $0.lowercased() == needle } }
        if let chosen = chooseBest(matched, layout: layout) {
          return match(chosen, query: ticket, layout: layout, directories: directories)
        }
      }
      let normalized = normalizeURL(trimmedURL)
      let contextMatched = spaces.filter { space in
        if let origin = space.config.origin, normalizeURL(origin) == normalized {
          return true
        }
        return space.config.contexts.contains {
          guard let value = $0.url ?? $0.path, value.contains("://") else {
            return false
          }
          return normalizeURL(value) == normalized
        }
      }
      if let chosen = chooseBest(contextMatched, layout: layout) {
        return match(chosen, query: nil, layout: layout, directories: directories)
      }
      if let repository = gitHubRepository(of: trimmedURL) {
        let needle = repository.lowercased()
        let matched = spaces.filter { space in
          space.config.repositories.contains { repositorySlug($0.repository).lowercased() == needle }
        }
        if let chosen = chooseBest(matched, layout: layout) {
          let directory =
            chosen.config.repositories.first { repositorySlug($0.repository).lowercased() == needle }
            .map { chosen.path + "/" + $0.path } ?? chosen.path
          return HerdrSpaceMatch(
            space: chosen, path: directory, directories: directories(chosen), herdr: herdrSpace(of: chosen, in: layout))
        }
      }
    }
    for candidate in [title, text] {
      guard let candidate, !candidate.isEmpty else {
        continue
      }
      for ticket in SpaceName.tickets(in: candidate) {
        let needle = ticket.lowercased()
        let matched = spaces.filter { space in space.tickets.contains { $0.lowercased() == needle } }
        if let chosen = chooseBest(matched, layout: layout) {
          return match(chosen, query: ticket, layout: layout, directories: directories)
        }
      }
    }
    return nil
  }

  private static func chooseBest(_ matches: [Space], layout: HerdrLayout?) -> Space? {
    return matches.first { herdrSpace(of: $0, in: layout)?.active == true } ?? matches.first
  }

  private static func match(
    _ space: Space, query: String?, layout: HerdrLayout?, directories: (Space) -> [String]
  ) -> HerdrSpaceMatch {
    var path = space.path
    if let query, let choice = SpaceCd.matchingChoice(for: query, in: space),
      choice >= 1, choice <= space.config.repositories.count
    {
      path = space.path + "/" + space.config.repositories[choice - 1].path
    }
    return HerdrSpaceMatch(
      space: space, path: path, directories: directories(space), herdr: herdrSpace(of: space, in: layout))
  }

  private static func normalizeURL(_ url: String) -> String {
    var cleaned = url.trimmingCharacters(in: .whitespacesAndNewlines)
    if let hash = cleaned.firstIndex(of: "#") {
      cleaned = String(cleaned[..<hash])
    }
    if let query = cleaned.firstIndex(of: "?") {
      cleaned = String(cleaned[..<query])
    }
    while cleaned.hasSuffix("/") {
      cleaned.removeLast()
    }
    return cleaned.lowercased()
  }

  private static func gitHubRepository(of url: String) -> String? {
    guard let parsed = URL(string: url), parsed.host?.lowercased() == "github.com" else {
      return nil
    }
    let parts = parsed.path.split(separator: "/").map(String.init)
    guard parts.count >= 2 else {
      return nil
    }
    return "\(parts[0])/\(parts[1])"
  }

  private static func repositorySlug(_ repository: String) -> String {
    let parts = repository.split(separator: "/").suffix(2)
    return parts.joined(separator: "/")
  }
}
