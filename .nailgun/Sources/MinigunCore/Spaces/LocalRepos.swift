import Foundation

/// A clone in the checkouts folder, e.g. `~/src/github.com/org/infra`.
public struct LocalRepo: Equatable, Hashable, Sendable {
  /// The clone's folder, expanded.
  public var path: String
  /// `<org>/<repo>`.
  public var name: String

  /// Returns a clone.
  public init(path: String, name: String) {
    self.path = path
    self.name = name
  }
}

/// The clones of `~/src/<forge>/<org>/<repo>`.
public enum LocalRepos {
  /// Folders of the checkouts folder that hold no forge.
  static let skipped: Set<String> = ["spaces", "worktrees"]

  /// Returns the clones in `checkouts`, sorted by name.
  public static func list(checkouts: String) -> [LocalRepo] {
    let root = Paths.expand(checkouts)
    let manager = FileManager.default
    var repos: [LocalRepo] = []
    for forge in children(of: root) where !skipped.contains(forge) {
      for org in children(of: root + "/" + forge) {
        for repo in children(of: root + "/" + forge + "/" + org) {
          let path = [root, forge, org, repo].joined(separator: "/")
          if manager.fileExists(atPath: path + "/.git") {
            repos.append(LocalRepo(path: path, name: org + "/" + repo))
          }
        }
      }
    }
    return repos.sorted { $0.name < $1.name }
  }

  /// Returns the clone named by `reference`: a path to a repository, or `<org>/<repo>` among `repos`.
  public static func resolve(_ reference: String, in repos: [LocalRepo]) -> LocalRepo? {
    let expanded = Paths.expand(reference)
    if expanded.hasPrefix("/") || reference.hasPrefix(".") {
      let path = SpaceStore.normalize(Paths.resolve(reference, base: FileManager.default.currentDirectoryPath))
      guard FileManager.default.fileExists(atPath: path + "/.git") else {
        return nil
      }
      let parts = path.split(separator: "/").map(String.init)
      let name = parts.suffix(2).joined(separator: "/")
      return repos.first { $0.path == path } ?? LocalRepo(path: path, name: name)
    }
    return repos.first { $0.name == reference } ?? repos.first { $0.name.hasSuffix("/" + reference) }
  }

  static func children(of folder: String) -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    return names.filter { name in
      var directory: ObjCBool = false
      return !name.hasPrefix(".")
        && FileManager.default.fileExists(atPath: folder + "/" + name, isDirectory: &directory) && directory.boolValue
    }
  }
}
