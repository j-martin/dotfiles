import Foundation

/// A clone in the checkouts directory, e.g. `~/src/github.com/org/infra`.
public struct LocalRepository: Equatable, Hashable, Sendable {
  /// The clone's directory, expanded.
  public var path: String
  /// `<org>/<repository>`.
  public var name: String

  /// Returns a clone.
  public init(path: String, name: String) {
    self.path = path
    self.name = name
  }
}

/// The clones of `~/src/<forge>/<org>/<repository>`.
public enum LocalRepositories {
  /// Directories of the checkouts directory that hold no forge.
  static let skipped: Set<String> = ["spaces", "worktrees"]

  /// Returns the clones in `checkouts`, sorted by name.
  public static func list(checkouts: String) -> [LocalRepository] {
    let root = Paths.expand(checkouts)
    let manager = FileManager.default
    var repositories: [LocalRepository] = []
    for forge in children(of: root) where !skipped.contains(forge) {
      for org in children(of: root + "/" + forge) {
        for repository in children(of: root + "/" + forge + "/" + org) {
          let path = [root, forge, org, repository].joined(separator: "/")
          if manager.fileExists(atPath: path + "/.git") {
            repositories.append(LocalRepository(path: path, name: org + "/" + repository))
          }
        }
      }
    }
    return repositories.sorted { $0.name < $1.name }
  }

  /// Returns the clone named by `reference`: a path to a repository, or `<org>/<repository>` among `repositories`.
  public static func resolve(_ reference: String, in repositories: [LocalRepository]) -> LocalRepository? {
    let expanded = Paths.expand(reference)
    if expanded.hasPrefix("/") || reference.hasPrefix(".") {
      let path = SpaceStore.normalize(Paths.resolve(reference, base: FileManager.default.currentDirectoryPath))
      guard FileManager.default.fileExists(atPath: path + "/.git") else {
        return nil
      }
      let parts = path.split(separator: "/").map(String.init)
      let name = parts.suffix(2).joined(separator: "/")
      return repositories.first { $0.path == path } ?? LocalRepository(path: path, name: name)
    }
    return repositories.first { $0.name == reference } ?? repositories.first { $0.name.hasSuffix("/" + reference) }
  }

  static func children(of directory: String) -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    return names.filter { name in
      var isDirectory: ObjCBool = false
      return !name.hasPrefix(".")
        && FileManager.default.fileExists(atPath: directory + "/" + name, isDirectory: &isDirectory)
        && isDirectory.boolValue
    }
  }
}
