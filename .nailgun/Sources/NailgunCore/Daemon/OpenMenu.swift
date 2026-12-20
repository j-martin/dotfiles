import Foundation

/// The entries of the menu bar's Open submenu: nailgun's config, snippet and data files and directories.
public enum OpenMenu {
  /// A file or directory to open.
  public struct Entry: Equatable, Sendable {
    public var path: String
    public var title: String
    public var isDirectory: Bool
  }

  /// Returns the entries of `groups` of paths that exist, each path once, in its first group, and the non-empty groups.
  /// `isDirectory` returns whether a path is a directory, nil when it does not exist. Directories are titled with a trailing
  /// slash, and paths under `home` start with `~`.
  public static func groups(_ groups: [[String]], home: String, isDirectory: (String) -> Bool?) -> [[Entry]] {
    var seen: Set<String> = []
    return groups.compactMap { paths in
      let entries = paths.compactMap { path -> Entry? in
        guard seen.insert(path).inserted, let directory = isDirectory(path) else {
          return nil
        }
        return Entry(path: path, title: title(path, home: home, isDirectory: directory), isDirectory: directory)
      }
      return entries.isEmpty ? nil : entries
    }
  }

  /// Returns the existence of `path` in the file system: true for a directory, false for a file, nil when missing.
  public static func fileSystemIsDirectory(_ path: String) -> Bool? {
    var directory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &directory) else {
      return nil
    }
    return directory.boolValue
  }

  private static func title(_ path: String, home: String, isDirectory: Bool) -> String {
    var title = path
    if path == home || path.hasPrefix(home + "/") {
      title = "~" + path.dropFirst(home.count)
    }
    return isDirectory && !title.hasSuffix("/") ? title + "/" : title
  }
}
