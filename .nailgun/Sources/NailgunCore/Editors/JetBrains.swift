import Foundation

/// Any IntelliJ based IDE, e.g. GoLand, IntelliJ IDEA, PyCharm or Android Studio.
public enum JetBrains {
  /// What a path is, for the lookups of the file of a window.
  public enum FileMode: Sendable {
    case directory, file
  }

  /// Returns whether the bundle ID is an IntelliJ based IDE.
  public static func matches(bundleID: String?) -> Bool {
    guard let bundleID else {
      return false
    }
    return bundleID.hasPrefix("com.jetbrains.") || bundleID.hasPrefix("com.google.android.studio")
  }

  /// Returns the project and file of a window title, `<project> – <file>`.
  public static func splitTitle(_ title: String) -> (project: String, file: String)? {
    guard let regex = try? NSRegularExpression(pattern: #"^(.*?)\s+–\s+(.+)$"#, options: [.dotMatchesLineSeparators]),
      let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
      let project = Range(match.range(at: 1), in: title), let file = Range(match.range(at: 2), in: title)
    else {
      return nil
    }
    return (String(title[project]), String(title[file]))
  }

  /// Returns the file path from the navigation bar components, when they start with the project directory name. The bar
  /// sometimes shows the symbol instead of the file, so it follows the existing directories, then looks for the file
  /// there.
  public static func navigationPath(
    root: String, components: [String], file: String, mode: (String) -> FileMode?
  ) -> String? {
    var trimmedRoot = root
    if trimmedRoot.hasSuffix("/") {
      trimmedRoot.removeLast()
    }
    guard let slash = trimmedRoot.lastIndex(of: "/") else {
      return nil
    }
    let parent = String(trimmedRoot[..<slash])
    let name = String(trimmedRoot[trimmedRoot.index(after: slash)...])
    guard !name.isEmpty, components.first == name else {
      return nil
    }
    var path = parent
    for component in components {
      let candidate = path + "/" + component
      if component == file && mode(candidate) == .file {
        return candidate
      }
      if mode(candidate) != .directory {
        break
      }
      path = candidate
    }
    let candidate = path + "/" + file
    return mode(candidate) == .file ? candidate : nil
  }

  /// Returns the file of the window title, `<project> – <file>`, when it is a path: the title shows the full path of
  /// files outside the project, e.g. `infra – ~/src/other/main.go`.
  public static func titlePath(title: String, home: String, mode: (String) -> FileMode?) -> String? {
    guard let file = splitTitle(title)?.file, file.hasPrefix("~") || file.hasPrefix("/") else {
      return nil
    }
    let path = file.hasPrefix("~") ? home + file.dropFirst() : file
    return mode(path) == .file ? path : nil
  }

  /// Returns the project directory of the tooltip of the project widget, e.g. `~/src/project`, nil when it is not a
  /// path.
  public static func projectRoot(tooltip: String, home: String) -> String? {
    guard tooltip.hasPrefix("~") || tooltip.hasPrefix("/") else {
      return nil
    }
    return tooltip.hasPrefix("~") ? home + tooltip.dropFirst() : tooltip
  }
}
