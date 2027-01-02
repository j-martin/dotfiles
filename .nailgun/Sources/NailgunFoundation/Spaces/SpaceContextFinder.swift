import Foundation

/// A link found in a ticket or a PR, with where it came from.
public struct FoundLink: Equatable, Sendable {
  public var url: String
  /// e.g. `from PLT-1`.
  public var note: String

  public init(url: String, note: String) {
    self.url = url
    self.note = note
  }
}

/// Adds the links found in a space's tickets and PRs to its `contexts`: those of known sources (`contextSources`)
/// directly, the others when asked (add, skip, always add the host's links, or never ask about the host). A found link removed from `space.yaml` goes to `contexts_ignored`, so it is never
/// added back.
public struct SpaceContextFinder {
  /// The file, in the space, listing the links already found.
  public static let foundFile = ".contexts-found"

  public var actions: SpaceActions
  /// Whether unknown links can be asked about; otherwise they are left for the next interactive sync.
  public var interactive: Bool
  /// The file of the hosts never to ask about, one per line.
  public var ignoredHostsPath: String
  /// Makes a host a context source for good, e.g. in the private settings' `spaces.contextSources`.
  public var trustHost: (String) throws -> Void

  /// Returns the finder.
  public init(
    actions: SpaceActions, interactive: Bool,
    ignoredHostsPath: String = Paths.expand("~/.local/share/nailgun/spaces/ignored-hosts"),
    trustHost: @escaping (String) throws -> Void = { _ in }
  ) {
    self.actions = actions
    self.interactive = interactive
    self.ignoredHostsPath = ignoredHostsPath
    self.trustHost = trustHost
  }

  /// Returns whether `url` is a ticket or a PR, already a task or a PR of the space rather than a context.
  static func isTaskOrPullRequest(_ url: String) -> Bool {
    let host = URL(string: url)?.host?.lowercased() ?? ""
    return host == "github.com" || host.hasSuffix(".github.com") || url.contains("/browse/")
  }

  /// Adds the `links` found for `space`, asking about the unknown ones when interactive. Returns the space.
  @discardableResult
  public func record(_ links: [FoundLink], in space: Space) throws -> Space {
    let current = actions.store.load(space.path)
    let found = Set(readLines(space.path + "/" + Self.foundFile))
    let listed = Set(current.config.contexts.compactMap(\.url) + current.config.contextsIgnored)
    var ignoredHosts = Set(readLines(ignoredHostsPath))
    var sources = actions.settings.contextSources
    var candidates: [FoundLink] = []
    var pending = 0
    for link in links where !candidates.contains(where: { $0.url == link.url }) {
      let host = URL(string: link.url)?.host?.lowercased() ?? ""
      if Self.isTaskOrPullRequest(link.url) || ignoredHosts.contains(host) {
        continue
      }
      if listed.contains(link.url) || found.contains(link.url)
        || ContextLinks.isKnown(link.url, sources: sources)
      {
        candidates.append(link)
        continue
      }
      guard interactive else {
        pending += 1
        continue
      }
      let choice = try actions.prompter.pickOne(
        "Add \(link.url) (\(link.note)) to the contexts of \(space.directory)?",
        items: ["Add", "Ignore it this time", "Always add the links of \(host)", "Always ignore \(host)"],
        preselected: 0)
      if choice == 0 {
        candidates.append(link)
      } else if choice == 2 {
        try trustHost(host)
        sources.append(host)
        candidates.append(link)
        actions.report("\(host) is now a context source")
      } else if choice == 3 {
        ignoredHosts.insert(host)
        try appendLine(host, to: ignoredHostsPath)
      }
    }
    if pending > 0 {
      actions.report("\(pending) links of unknown sites in \(space.directory): the next `msy` asks about them")
    }
    guard !candidates.isEmpty else {
      return current
    }
    return try write(candidates, in: space)
  }

  private func write(_ links: [FoundLink], in space: Space) throws -> Space {
    let foundPath = space.path + "/" + Self.foundFile
    let changed: Bool = try SpaceLock.with(space: space.path) {
      let current = actions.store.load(space.path)
      var found = readLines(foundPath)
      var contexts = current.config.contexts
      var ignored = current.config.contextsIgnored
      for link in links {
        if contexts.contains(where: { $0.url == link.url }) || ignored.contains(link.url) {
          if !found.contains(link.url) {
            found.append(link.url)
          }
        } else if found.contains(link.url) {
          ignored.append(link.url)
        } else {
          contexts.append(SpaceContext(url: link.url, note: link.note))
          found.append(link.url)
        }
      }
      try (found.joined(separator: "\n") + "\n").write(toFile: foundPath, atomically: true, encoding: .utf8)
      guard contexts != current.config.contexts || ignored != current.config.contextsIgnored else {
        return false
      }
      var text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      if contexts != current.config.contexts {
        text = SpaceYAML.replace(key: "contexts", with: SpaceYAML.value(of: contexts), in: text)
      }
      if ignored != current.config.contextsIgnored {
        text = SpaceYAML.replace(
          key: "contextsIgnored", with: .list(ignored.map { .scalar($0) }),
          in: SpaceYAML.remove(key: "contexts_ignored", in: text))
      }
      try text.write(toFile: current.configPath, atomically: true, encoding: .utf8)
      return true
    }
    let space = actions.store.load(space.path)
    if changed {
      try SpaceAgentsFile.write(space)
    }
    return space
  }

  private func readLines(_ path: String) -> [String] {
    let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    return text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
  }

  private func appendLine(_ line: String, to path: String) throws {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    let lines = readLines(path) + [line]
    try (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
  }
}
