import Foundation

/// The local part of `space sync`: `repositories` from the space's directories, the `contexts/` links and the generated
/// `AGENTS.md`.
public struct SpaceSync {
  /// Entries of a space directory that are not repositories.
  public static let reserved: Set<String> = [
    Space.configFile, SpaceAgentsFile.name, SpaceAgentsFile.claudeName, SpaceAgentsFile.notesName, "contexts",
    SpaceLock.file,
  ]
  public static let contextsDirectory = "contexts"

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

  /// Returns the repositories found in `space`'s directory, in its directories or one level down (e.g. `group/api`): worktrees, of a
  /// regular or a bare repository, and clones; those already listed keep their place, new ones are appended by directory.
  public func repositories(of space: Space) -> [SpaceRepository] {
    var found: [String: SpaceRepository] = [:]
    for name in Self.directories(in: space.path) where !Self.reserved.contains(name) {
      if let repository = repository(directory: name, in: space) {
        found[name] = repository
        continue
      }
      for child in Self.directories(in: space.path + "/" + name) {
        let directory = name + "/" + child
        if let repository = repository(directory: directory, in: space) {
          found[directory] = repository
        }
      }
    }
    var result = space.config.repositories.compactMap { found.removeValue(forKey: $0.path) }
    result += found.values.sorted { $0.path < $1.path }
    return result
  }

  /// Returns the names of the directories in `path`, not hidden, never following a link.
  private static func directories(in path: String) -> [String] {
    let manager = FileManager.default
    return ((try? manager.contentsOfDirectory(atPath: path)) ?? []).filter { name in
      var directory: ObjCBool = false
      return !name.hasPrefix(".") && (try? manager.destinationOfSymbolicLink(atPath: path + "/" + name)) == nil
        && manager.fileExists(atPath: path + "/" + name, isDirectory: &directory) && directory.boolValue
    }
  }

  /// Returns the repository at `directory` of `space`, a worktree or a clone (its own checkout), nil when it is neither.
  private func repository(directory: String, in space: Space) -> SpaceRepository? {
    let path = space.path + "/" + directory
    if let main = SpaceGit.mainCheckout(ofWorktree: path) {
      return entry(directory: directory, checkout: main, branch: SpaceGit.branch(at: path), in: space)
    }
    if SpaceGit.isClone(at: path) {
      return entry(directory: directory, checkout: path, branch: SpaceGit.branch(at: path), in: space)
    }
    return nil
  }

  private func entry(directory: String, checkout: String, branch: String?, in space: Space) -> SpaceRepository {
    let name = Self.repositoryName(checkout: checkout, isClone: checkout == space.path + "/" + directory)
    let ticket = branch.flatMap { settings.branchTemplate(space: space.config, repository: name).ticket(in: $0) }
    return SpaceRepository(path: directory, repository: Paths.abbreviate(checkout), branch: branch, ticket: ticket)
  }

  /// Returns the `<owner>/<name>` of `checkout`: its last two directories (`.git` dropped, for a bare repository), or for a
  /// clone in a space, its GitHub `origin`, else its directory.
  static func repositoryName(checkout: String, isClone: Bool) -> String {
    if isClone {
      return SpaceNetworkSync.gitHubRepository(at: checkout) ?? (checkout as NSString).lastPathComponent
    }
    let name = checkout.split(separator: "/").suffix(2).joined(separator: "/")
    return name.hasSuffix(".git") ? String(name.dropLast(4)) : name
  }

  /// Returns the `contexts/` link name of each directory context, by its expanded path: its basename, with its parent's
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

  /// Makes `<space>/contexts/` hold one link per directory context: adds the missing ones, fixes those pointing
  /// elsewhere and removes links no longer listed. Other files there are left alone.
  public func syncContexts(of space: Space) throws {
    let manager = FileManager.default
    let directory = space.path + "/" + Self.contextsDirectory
    let links = Self.contextLinks(space.config.contexts, base: space.path)
    let wanted = Dictionary(links.map { ($0.name, $0.target) }, uniquingKeysWith: { first, _ in first })
    if !links.isEmpty {
      try manager.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }
    for name in (try? manager.contentsOfDirectory(atPath: directory)) ?? [] {
      let path = directory + "/" + name
      guard let destination = try? manager.destinationOfSymbolicLink(atPath: path) else {
        continue
      }
      if wanted[name] != destination {
        try manager.removeItem(atPath: path)
      }
    }
    for (name, target) in links where (try? manager.destinationOfSymbolicLink(atPath: directory + "/" + name)) == nil {
      try manager.createSymbolicLink(atPath: directory + "/" + name, withDestinationPath: target)
    }
    if links.isEmpty, (try? manager.contentsOfDirectory(atPath: directory))?.isEmpty == true {
      try manager.removeItem(atPath: directory)
    }
  }

  /// Returns the warnings of the clones of `space` (not worktrees) that are the only copy of some of their work, see
  /// `SpaceGit.unsavedWork`: `space rm` archives a clone with its space, and `space prune` deletes the archives.
  public static func unsavedClones(of space: Space) -> [String] {
    return space.config.repositories.compactMap { repository in
      let directory = space.path + "/" + repository.path
      guard Paths.expand(repository.repository) == directory, let reasons = SpaceGit.unsavedWork(ofClone: directory)
      else {
        return nil
      }
      return
        "\(space.directory)/\(repository.path) is the only copy of its work (\(reasons)): `space rm` would archive it, "
        + "later deleted with the archives; push it or move it out of the space"
    }
  }

  /// Syncs the local part of `space` under its lock: the `contexts/` links, `repositories` written back to `space.yaml` when
  /// they changed or are still under `repos`, and `AGENTS.md`. Returns the space as written.
  @discardableResult
  public func syncLocal(_ space: Space, store: SpaceStore) throws -> Space {
    let synced = try SpaceLock.with(space: space.path) {
      var current = try store.loadChecked(space.path)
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
      if edited.split(separator: "\n").contains(where: { $0.hasPrefix("groups:") }) {
        edited = SpaceYAML.remove(key: "groups", in: edited)
      }
      let repositories = repositories(of: current)
      let legacy = edited.split(separator: "\n").contains { $0.hasPrefix("repos:") }
      if repositories != current.config.repositories || legacy {
        edited = SpaceYAML.replace(
          key: "repositories", with: SpaceYAML.value(of: repositories), in: edited, after: legacy ? "repos" : nil)
        edited = legacy ? SpaceYAML.remove(key: "repos", in: edited) : edited
        current.config.repositories = repositories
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
