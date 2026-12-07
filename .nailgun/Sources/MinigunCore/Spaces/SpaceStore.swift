import Foundation

/// The spaces of `~/src/spaces`, read from disk.
public struct SpaceStore: Sendable {
  /// The default folder of the spaces.
  public static let defaultRoot = "~/src/spaces"
  /// The folder archived spaces are moved to, skipped by `list` and `which`.
  public static let archiveFolder = ".archive"

  /// The folder holding the spaces, expanded.
  public var root: String

  /// Returns the store of the spaces in `root`.
  public init(root: String = SpaceStore.defaultRoot) {
    self.root = Paths.expand(root)
  }

  /// Errors reading or writing spaces.
  public struct Failure: Error, CustomStringConvertible {
    public let description: String
  }

  /// Returns the spaces, most recent folder first, undated ones last by name; `archived` lists the archive instead.
  public func list(archived: Bool = false) -> [Space] {
    let folder = archived ? root + "/" + SpaceStore.archiveFolder : root
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    let spaces = names.filter { !$0.hasPrefix(".") && isDirectory(folder + "/" + $0) }.map { load(folder + "/" + $0) }
    return spaces.sorted { lhs, rhs in
      switch (SpaceName.date(of: lhs.folder), SpaceName.date(of: rhs.folder)) {
      case (nil, nil): return lhs.folder < rhs.folder
      case (nil, _): return false
      case (_, nil): return true
      default: return lhs.folder > rhs.folder
      }
    }
  }

  /// Creates the `catchall` space, for terminals no space holds, unless it exists. Returns it.
  @discardableResult
  public func ensureCatchall() throws -> Space {
    return try ensureUndated(
      SpaceName.catchall,
      text: "# Terminals no space holds land here; `msc` makes a space for those that belong together.\n")
  }

  /// Creates the undated space `name`, e.g. `dotfiles`, standing for `root` when given, unless it exists. Returns it.
  @discardableResult
  public func ensureUndated(_ name: String, root folder: String? = nil, text: String? = nil) throws -> Space {
    guard !name.isEmpty, !name.contains("/"), SpaceName.date(of: name) == nil else {
      throw Failure(description: "\(name) is not an undated space name")
    }
    let path = root + "/" + name
    if !FileManager.default.fileExists(atPath: path + "/" + Space.configFile) {
      try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
      let body = text ?? (folder.map { "root: \(SpaceYAML.quote($0))\n" } ?? "")
      try body.write(toFile: path + "/" + Space.configFile, atomically: true, encoding: .utf8)
    }
    return load(path)
  }

  /// Returns the space in `path`, with an empty configuration when its `space.yaml` is missing or invalid.
  public func load(_ path: String) -> Space {
    let space = Space(path: path)
    guard let text = try? String(contentsOfFile: space.configPath, encoding: .utf8),
      let config = try? SpaceConfig.parse(text)
    else {
      return space
    }
    return Space(path: path, config: config)
  }

  /// Sets the space's `name` in `space.yaml` under its lock, e.g. when its Herdr space is renamed, and returns it.
  @discardableResult
  public func rename(_ space: Space, to name: String) throws -> Space {
    try SpaceLock.with(space: space.path) {
      let text = (try? String(contentsOfFile: space.configPath, encoding: .utf8)) ?? ""
      let edited = SpaceYAML.replace(key: "name", with: .scalar(name), in: text)
      try edited.write(toFile: space.configPath, atomically: true, encoding: .utf8)
    }
    return load(space.path)
  }

  /// Returns the space named `name`: a folder name, a folder name without its date, or a path.
  public func find(_ name: String) -> Space? {
    if name.contains("/") {
      let path = Paths.expand(name)
      return isDirectory(path) ? load(path) : nil
    }
    let spaces = list()
    return spaces.first { $0.folder == name } ?? spaces.first { SpaceName.undated($0.folder) == name }
  }

  /// A space holding a path, and where the path is in it.
  public struct Match: Equatable, Sendable {
    public var space: Space
    /// The path through the space folder, e.g. `<space>/infra/x.go` for a file of a symlinked repo.
    public var path: String

    /// Returns a match.
    public init(space: Space, path: String) {
      self.space = space
      self.path = path
    }
  }

  /// Returns the spaces holding `path`: the deepest of the space folders, their `root:` and the targets of their
  /// symlinks (repos and `contexts/`) that hold it. Paths are compared as given, not resolved, so a path through a
  /// symlinked repo still matches its space. Several spaces sharing the deepest match (a repo symlinked into each) are
  /// all returned. Without `homeRoot`, a `root:` of the home folder (the `dotfiles` space) or a symlink to it holds
  /// nothing, so a repo of the home folder is not taken as one of its repos.
  public func which(_ path: String, homeRoot: Bool = true) -> [Match] {
    return which(path, homeRoot: homeRoot, among: list())
  }

  /// Returns the one space holding `path`, a `root:` of the home folder not counting, nil when none or several do.
  public func holding(_ path: String) -> Space? {
    let matches = which(path, homeRoot: false)
    return matches.count == 1 ? matches[0].space : nil
  }

  /// Returns the spaces of `spaces` holding `path`, see `which(_:homeRoot:)`, for callers matching many paths against
  /// one listing.
  public func which(_ path: String, homeRoot: Bool = true, among spaces: [Space]) -> [Match] {
    let home = Self.normalize(Paths.expand("~"))
    let target = Self.normalize(Paths.expand(path))
    var best: [Match] = []
    var bestDepth = -1
    func consider(_ space: Space, holder: String, through: String) {
      guard target == holder || target.hasPrefix(holder == "/" ? "/" : holder + "/") else {
        return
      }
      let depth = holder.split(separator: "/").count
      let rest = String(target.dropFirst(holder.count))
      let match = Match(space: space, path: through + rest)
      if depth > bestDepth {
        best = [match]
        bestDepth = depth
      } else if depth == bestDepth, !best.contains(where: { $0.space.path == space.path }) {
        best.append(match)
      }
    }
    for space in spaces {
      consider(space, holder: space.path, through: space.path)
      if space.root != space.path, homeRoot || Self.normalize(space.root) != home {
        consider(space, holder: Self.normalize(space.root), through: space.path)
      }
      for (link, destination) in symlinks(of: space) where homeRoot || destination != home {
        consider(space, holder: destination, through: link)
      }
    }
    return best
  }

  /// Returns the folders whose files belong to `space`: its folder, its `root:` (unless the home folder without
  /// `homeRoot`) and the targets of its symlinks.
  public func folders(of space: Space, homeRoot: Bool = true) -> [String] {
    var folders = [space.path]
    let root = Self.normalize(space.root)
    if root != space.path, homeRoot || root != Self.normalize(Paths.expand("~")) {
      folders.append(root)
    }
    return folders + symlinks(of: space).map(\.destination)
  }

  /// Returns the symlinks of `space` (its top-level entries and those of `contexts/`) with their resolved targets.
  func symlinks(of space: Space) -> [(link: String, destination: String)] {
    var links: [(String, String)] = []
    for folder in [space.path, space.path + "/contexts"] {
      for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
        let link = folder + "/" + name
        guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else {
          continue
        }
        links.append((link, Self.normalize(Paths.resolve(destination, base: folder))))
      }
    }
    return links
  }

  /// Returns `path` without empty, `.` and `..` components, lexically: `standardizingPath` would also drop
  /// `/private` from `/private/var/…`, which git and symlinks keep.
  static func normalize(_ path: String) -> String {
    var parts: [Substring] = []
    for part in path.split(separator: "/") where part != "." {
      if part == ".." {
        _ = parts.popLast()
      } else {
        parts.append(part)
      }
    }
    return "/" + parts.joined(separator: "/")
  }

  func isDirectory(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
  }
}
