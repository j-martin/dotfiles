import Foundation

/// An app, or another result of the launcher, e.g. a System Settings pane, opened by its `path`.
public struct LauncherApp: Equatable, Sendable {
  public var name: String
  public var path: String
  /// When it was installed, i.e. added to its directory, nil when unknown, e.g. for a System Settings pane.
  public var installedAt: Date?

  /// The text a query matches: the name, then the submenus of a nailgun command, e.g. `Sync Spaces`.
  public var searchText: String {
    return Launcher.isCommand(self)
      ? name + " " + Launcher.menus(of: self).replacingOccurrences(of: " › ", with: " ") : name
  }

  public init(name: String, path: String, installedAt: Date? = nil) {
    self.name = name
    self.path = path
    self.installedAt = installedAt
  }
}

/// The ranking of the launcher's results.
public enum Launcher {
  /// How long a newly installed app leads the launcher without a query.
  public static let recentInstall: TimeInterval = 3600

  /// Scheme of the paths of nailgun's own commands, those of its menu bar, e.g. `nailgun-command:Spaces › Sync`.
  public static let commandPrefix = "nailgun-command:"

  /// Returns the launcher entry of the menu bar command `title` under the submenus `menus`, e.g. `["Spaces"]`.
  public static func command(_ title: String, in menus: [String]) -> LauncherApp {
    return LauncherApp(name: title, path: commandPrefix + (menus + [title]).joined(separator: " › "))
  }

  /// Returns the submenus holding the command `app`, e.g. `Spaces › Agents`, nailgun's menu itself as `Menu`.
  public static func menus(of app: LauncherApp) -> String {
    let parts = app.path.dropFirst(commandPrefix.count).components(separatedBy: " › ").dropLast()
    return parts.isEmpty ? "Menu" : parts.joined(separator: " › ")
  }

  /// Returns whether `app` is one of nailgun's commands rather than an app or a System Settings pane.
  public static func isCommand(_ app: LauncherApp) -> Bool {
    return app.path.hasPrefix(commandPrefix)
  }

  /// Returns the `commands` the launcher lists for `query`: every one for a query, only those run before (a
  /// frecency) without one, so the apps keep leading the launcher until a command is used.
  public static func commands(_ commands: [LauncherApp], query: String, frecency: Frecency, now: Date)
    -> [LauncherApp]
  {
    guard query.trimmingCharacters(in: .whitespaces).isEmpty else {
      return commands
    }
    return commands.filter { frecency.score($0.path, now: now) > 0 }
  }

  /// The apps the launcher never lists, besides the `launcherHiddenApps` setting: nailgun itself.
  public static let alwaysHidden = ["Nailgun"]

  /// Returns the `apps` whose name matches none of the shell globs `hidden` nor `alwaysHidden` (`fnmatch`, case
  /// ignored, `*` matching `/` too), e.g. `https/chrome.google.com/webstore/*` for the copies of a web store page
  /// Chrome made apps of. `:` and `/` are the same character, as in Finder, which shows the `:` of a file name as `/`,
  /// and a run of them matches one.
  public static func visible(_ apps: [LauncherApp], hiding hidden: [String]) -> [LauncherApp] {
    let globs = (hidden + alwaysHidden).map(slashed)
    return apps.filter { app in !globs.contains { fnmatch($0, slashed(app.name), FNM_CASEFOLD) == 0 } }
  }

  /// Returns `text` with its `:` and `/` as `/`, a run of them as one, e.g. `https:::chrome.google.com` as
  /// `https/chrome.google.com`, the name Chrome gives an app of `https://chrome.google.com`.
  private static func slashed(_ text: String) -> String {
    return text.replacingOccurrences(of: "[:/]+", with: "/", options: .regularExpression)
  }

  /// Returns the `apps` matching `query`, best first, with the shared picker matcher (fzf's scoring, typos ranked
  /// last); ties go to the frecency of their path, then the name. An empty query lists the apps installed within
  /// `recentInstall` first, the latest first, then every other app by frecency.
  public static func rank(_ apps: [LauncherApp], query: String, frecency: Frecency, now: Date) -> [LauncherApp] {
    let scores = Dictionary(apps.map { ($0.path, frecency.score($0.path, now: now)) }, uniquingKeysWith: max)
    let ranked = FuzzyMatcher.rank(apps, query: FuzzyQuery(query), text: \.searchText) { left, right in
      let leftScore = scores[left.path] ?? 0
      let rightScore = scores[right.path] ?? 0
      if leftScore != rightScore {
        return leftScore > rightScore
      }
      return left.name.localizedStandardCompare(right.name) == .orderedAscending
    }.map(\.item)
    guard query.trimmingCharacters(in: .whitespaces).isEmpty else {
      return ranked
    }
    let isRecent = { (app: LauncherApp) in app.installedAt.map { now.timeIntervalSince($0) < recentInstall } ?? false }
    let recent = ranked.filter(isRecent).sorted { ($0.installedAt ?? now) > ($1.installedAt ?? now) }
    return recent + ranked.filter { !isRecent($0) }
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
