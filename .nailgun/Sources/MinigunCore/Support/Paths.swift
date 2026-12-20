import Foundation

/// Path helpers.
public enum Paths {
  /// Returns `path` with a leading `~` replaced by the home directory.
  public static func expand(_ path: String) -> String {
    return (path as NSString).expandingTildeInPath
  }

  /// Returns `path` expanded, and relative to `base` unless absolute.
  public static func resolve(_ path: String, base: String) -> String {
    let expanded = expand(path)
    if expanded.hasPrefix("/") {
      return expanded
    }
    return (base as NSString).appendingPathComponent(expanded)
  }

  /// Returns the current directory as the shell gives it, `$PWD` with its symlinks (e.g. a repository symlinked in a space),
  /// when it is the current directory, else the resolved current directory, `current`.
  public static func currentDirectory(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    current: String = FileManager.default.currentDirectoryPath
  ) -> String {
    guard let logical = environment["PWD"], logical.hasPrefix("/"),
      URL(fileURLWithPath: logical).resolvingSymlinksInPath().path
        == URL(fileURLWithPath: current).resolvingSymlinksInPath().path
    else {
      return current
    }
    return logical
  }

  /// Returns `path` with the home directory replaced by `~`.
  public static func abbreviate(_ path: String, home: String = NSHomeDirectory()) -> String {
    if path == home {
      return "~"
    }
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
  }
}
