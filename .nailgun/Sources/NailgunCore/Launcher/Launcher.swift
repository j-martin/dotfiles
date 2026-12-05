import Foundation

/// An app, or another result of the launcher, e.g. a System Settings pane, opened by its `path`.
public struct LauncherApp: Equatable, Sendable {
  public var name: String
  public var path: String

  public init(name: String, path: String) {
    self.name = name
    self.path = path
  }
}

/// The ranking of the launcher's results.
public enum Launcher {
  /// Returns the `apps` matching `query`, best first, with the shared picker matcher (fzf's scoring, typos ranked
  /// last); ties go to the frecency of their path, then the name. An empty query lists every app by frecency.
  public static func rank(_ apps: [LauncherApp], query: String, frecency: Frecency, now: Date) -> [LauncherApp] {
    let scores = Dictionary(apps.map { ($0.path, frecency.score($0.path, now: now)) }, uniquingKeysWith: max)
    return FuzzyMatcher.rank(apps, query: FuzzyQuery(query), text: \.name) { left, right in
      let leftScore = scores[left.path] ?? 0
      let rightScore = scores[right.path] ?? 0
      if leftScore != rightScore {
        return leftScore > rightScore
      }
      return left.name.localizedStandardCompare(right.name) == .orderedAscending
    }.map(\.item)
  }
}

/// System Settings panes, the app extensions of the `com.apple.Settings.extension.ui` point.
public enum SettingsPanes {
  /// Scheme of the URLs opening a pane by its extension's bundle ID.
  public static let urlPrefix = "x-apple.systempreferences:"

  /// Returns the launcher entry of an extension's `Info.plist`, nil when it is not a System Settings pane.
  public static func entry(info: [String: Any]) -> LauncherApp? {
    let attributes = info["EXAppExtensionAttributes"] as? [String: Any]
    guard attributes?["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
      let identifier = info["CFBundleIdentifier"] as? String,
      let name = info["CFBundleDisplayName"] as? String ?? (info["CFBundleName"] as? String).map(readableName)
    else {
      return nil
    }
    return LauncherApp(name: name, path: urlPrefix + identifier)
  }

  /// Returns a bundle name without its extension suffix and with its words split, e.g.
  /// `SoftwareUpdateSettingsExtension` -> `Software Update`.
  static func readableName(_ bundleName: String) -> String {
    var name = bundleName
    for suffix in ["SettingsExtension", "Settings Extension", "Extension", "Ext"] where name.hasSuffix(suffix) {
      name = String(name.dropLast(suffix.count))
      break
    }
    var words = ""
    for (index, character) in name.enumerated() {
      let previous = index > 0 ? name[name.index(name.startIndex, offsetBy: index - 1)] : " "
      if character.isUppercase && previous.isLowercase {
        words.append(" ")
      }
      words.append(character)
    }
    return words.trimmingCharacters(in: .whitespaces)
  }
}
