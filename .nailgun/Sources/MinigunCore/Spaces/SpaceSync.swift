import Foundation

/// The local part of `space sync`: `repos` from the space's folders, the `contexts/` links and the generated
/// `AGENTS.md`.
public struct SpaceSync {
  /// Entries of a space folder that are not repos.
  public static let reserved: Set<String> = [
    Space.configFile, SpaceAgentsFile.name, SpaceAgentsFile.claudeName, SpaceAgentsFile.notesName, "contexts",
    SpaceLock.file,
  ]
  public static let contextsFolder = "contexts"

  public var settings: SpacesSettings
  public var report: (String) -> Void

  /// Returns the sync of spaces with `settings`, telling what needs attention through `report` (stderr by default).
  public init(
    settings: SpacesSettings,
    report: @escaping (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
  ) {
    self.settings = settings
    self.report = report
  }

  /// Returns the repos found in `space`'s folder: worktrees and symlinked repos, those already listed keeping their
  /// place, new ones appended by folder name.
  public func repos(of space: Space) -> [SpaceRepo] {
    let manager = FileManager.default
    let names = ((try? manager.contentsOfDirectory(atPath: space.path)) ?? []).filter {
      !$0.hasPrefix(".") && !Self.reserved.contains($0)
    }
    var found: [String: SpaceRepo] = [:]
    for name in names {
      let path = space.path + "/" + name
      let repo: SpaceRepo
      if let destination = try? manager.destinationOfSymbolicLink(atPath: path) {
        let target = Paths.resolve(destination, base: space.path)
        guard manager.fileExists(atPath: target + "/.git") else {
          continue
        }
        repo = entry(folder: name, checkout: target, kind: .symlink, branch: SpaceGit.branch(at: target), in: space)
      } else if let main = SpaceGit.mainCheckout(ofWorktree: path) {
        repo = entry(folder: name, checkout: main, kind: .worktree, branch: SpaceGit.branch(at: path), in: space)
      } else {
        continue
      }
      found[name] = repo
    }
    var result = space.config.repos.compactMap { found.removeValue(forKey: $0.path) }
    result += found.values.sorted { $0.path < $1.path }
    return result
  }

  private func entry(folder: String, checkout: String, kind: SpaceRepoKind, branch: String?, in space: Space)
    -> SpaceRepo
  {
    let name = checkout.split(separator: "/").suffix(2).joined(separator: "/")
    let ticket = branch.flatMap { settings.branchTemplate(space: space.config, repo: name).ticket(in: $0) }
    return SpaceRepo(path: folder, repo: Paths.abbreviate(checkout), kind: kind, branch: branch, ticket: ticket)
  }

  /// Returns the `contexts/` link name of each folder context, by its expanded path: its basename, with its parent's
  /// name too when another context took it, e.g. `projectx-notes`.
  public static func contextLinks(_ contexts: [SpaceContext], base: String) -> [(name: String, target: String)] {
    var links: [(String, String)] = []
    var taken: Set<String> = []
    for context in contexts {
      guard let path = context.path else {
        continue
      }
      let target = Paths.resolve(path, base: base)
      var name = (target as NSString).lastPathComponent
      if taken.contains(name) {
        let parent = ((target as NSString).deletingLastPathComponent as NSString).lastPathComponent
        name = name + "-" + parent
      }
      var unique = name
      var number = 2
      while taken.contains(unique) {
        unique = name + "-\(number)"
        number += 1
      }
      taken.insert(unique)
      links.append((unique, target))
    }
    return links
  }

  /// Makes `<space>/contexts/` hold one link per folder context: adds the missing ones, fixes those pointing
  /// elsewhere and removes links no longer listed. Other files there are left alone.
  public func syncContexts(of space: Space) throws {
    let manager = FileManager.default
    let folder = space.path + "/" + Self.contextsFolder
    let links = Self.contextLinks(space.config.contexts, base: space.path)
    let wanted = Dictionary(links.map { ($0.name, $0.target) }, uniquingKeysWith: { first, _ in first })
    if !links.isEmpty {
      try manager.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    for name in (try? manager.contentsOfDirectory(atPath: folder)) ?? [] {
      let path = folder + "/" + name
      guard let destination = try? manager.destinationOfSymbolicLink(atPath: path) else {
        continue
      }
      if wanted[name] != destination {
        try manager.removeItem(atPath: path)
      }
    }
    for (name, target) in links where (try? manager.destinationOfSymbolicLink(atPath: folder + "/" + name)) == nil {
      try manager.createSymbolicLink(atPath: folder + "/" + name, withDestinationPath: target)
    }
    if links.isEmpty, (try? manager.contentsOfDirectory(atPath: folder))?.isEmpty == true {
      try manager.removeItem(atPath: folder)
    }
  }

  /// Syncs the local part of `space` under its lock: the `contexts/` links, `repos` written back to `space.yaml` when
  /// they changed, and `AGENTS.md`. Returns the space as written.
  @discardableResult
  public func syncLocal(_ space: Space, store: SpaceStore) throws -> Space {
    let synced = try SpaceLock.with(space: space.path) {
      var current = store.load(space.path)
      try syncContexts(of: current)
      let text = (try? String(contentsOfFile: current.configPath, encoding: .utf8)) ?? ""
      var edited = text
      if let wanted = current.ephemeralType,
        current.config.type != wanted.type || current.config.subtype != wanted.subtype
      {
        edited = SpaceYAML.replace(key: "type", with: .scalar(wanted.type.rawValue), in: edited)
        edited = SpaceYAML.replace(
          key: "subtype", with: .scalar(wanted.subtype.rawValue), in: edited, after: "type")
        current.config.type = wanted.type
        current.config.subtype = wanted.subtype
      }
      let repos = repos(of: current)
      if repos != current.config.repos {
        edited = SpaceYAML.replace(key: "repos", with: SpaceYAML.value(of: repos), in: edited)
        current.config.repos = repos
      }
      if edited != text {
        try edited.write(toFile: current.configPath, atomically: true, encoding: .utf8)
      }
      try SpaceAgentsFile.write(current)
      return current
    }
    if settings.ideProject {
      try SpaceIDEProject(report: report).write(synced)
    }
    return synced
  }
}
