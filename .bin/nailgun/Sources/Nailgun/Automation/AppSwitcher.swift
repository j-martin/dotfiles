import AppKit
import NailgunCore

/// Launches or focuses apps by name: a frontmost app cycles
/// to its next window, an app not answering is left alone, and the pointer goes back where it was in the window.
enum AppSwitcher {
  /// Seconds a running app has to become frontmost.
  static let switchTimeout: TimeInterval = 2
  /// Seconds a launched app has to become frontmost.
  static let launchTimeout: TimeInterval = 5

  private static var pointerPositions: [String: CGPoint] = [:]
  private static var paths: [String: URL] = [:]

  /// Focuses the app `name`, or its next window when it is frontmost, then calls `completion` with whether it is
  /// frontmost in time.
  static func launchOrCycleFocus(_ name: String, completion: ((Bool) -> Void)? = nil) {
    if let window = Window.focused() {
      pointerPositions[window.title] = currentPointer()
    }
    let frontmost = NSWorkspace.shared.frontmostApplication
    if let frontmost, displayName(frontmost) == name {
      cycleWindows(of: frontmost)
      completion?(true)
      return
    }
    launchOrFocus(name) { ok in
      if ok {
        restorePointer()
      }
      completion?(ok)
    }
  }

  /// Launches or focuses the app `name` unless it is not responding, then calls `completion` with whether it is
  /// frontmost in time, showing an alert otherwise.
  static func launchOrFocus(_ name: String, completion: ((Bool) -> Void)? = nil) {
    if let app = running(name) {
      guard Accessibility.isResponsive(pid: app.processIdentifier) else {
        abort("\(name) is not responding, aborted")
        completion?(false)
        return
      }
      app.unhide()
      app.activate()
      waitUntilFrontmost(name, deadline: Date().addingTimeInterval(switchTimeout), completion: completion)
      return
    }
    guard let url = path(of: name) else {
      abort("\(name) not found")
      completion?(false)
      return
    }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      DispatchQueue.main.async {
        if let error {
          abort("Could not open \(name): \(error.localizedDescription)")
          completion?(false)
          return
        }
        waitUntilFrontmost(name, deadline: Date().addingTimeInterval(launchTimeout), completion: completion)
      }
    }
  }

  /// Returns the name of `app` as shown in the Finder, without `.app`.
  static func displayName(_ app: NSRunningApplication) -> String? {
    if let url = app.bundleURL {
      return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    return app.localizedName
  }

  private static func running(_ name: String) -> NSRunningApplication? {
    return NSWorkspace.shared.runningApplications.first {
      $0.activationPolicy == .regular && ($0.localizedName == name || displayName($0) == name)
    }
  }

  private static func cycleWindows(of app: NSRunningApplication) {
    let windows = Window.all(pid: app.processIdentifier).sorted { $0.id > $1.id }
    guard let focused = Window.focused(), windows.count > 1,
      let index = windows.firstIndex(where: { $0.id == focused.id })
    else {
      return
    }
    let next = windows[(index + 1) % windows.count]
    next.focus()
    if let position = pointerPositions[next.title] {
      CGWarpMouseCursorPosition(position)
    } else {
      WindowActions.pointAtTitle(next.frame)
    }
  }

  private static func waitUntilFrontmost(_ name: String, deadline: Date, completion: ((Bool) -> Void)?) {
    if let app = NSWorkspace.shared.frontmostApplication, app.localizedName == name || displayName(app) == name {
      completion?(true)
      return
    }
    if Date() > deadline {
      abort("\(name) did not come to the front, aborted")
      completion?(false)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
      waitUntilFrontmost(name, deadline: deadline, completion: completion)
    }
  }

  private static func restorePointer() {
    guard let window = Window.focused() else {
      return
    }
    if let position = pointerPositions[window.title] {
      CGWarpMouseCursorPosition(position)
    } else {
      WindowActions.pointAtTitle(window.frame)
    }
  }

  private static func currentPointer() -> CGPoint {
    return CGEvent(source: nil)?.location ?? .zero
  }

  /// Returns the app bundle named `name`, in the usual folders, including the web apps of `~/Applications`, then
  /// through Spotlight.
  static func path(of name: String) -> URL? {
    if let cached = paths[name], FileManager.default.fileExists(atPath: cached.path) {
      return cached
    }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var folders = [
      "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
      "/System/Library/CoreServices", "\(home)/Applications",
    ]
    for folder in ["/Applications", "\(home)/Applications"] {
      let children = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
      folders += children.filter { !$0.hasSuffix(".app") && !$0.hasPrefix(".") }.map { "\(folder)/\($0)" }
    }
    for folder in folders {
      let candidate = "\(folder)/\(name).app"
      if FileManager.default.fileExists(atPath: candidate) {
        paths[name] = URL(fileURLWithPath: candidate)
        return paths[name]
      }
    }
    let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    let query = "kMDItemContentType == 'com.apple.application-bundle' && kMDItemFSName == '\(escaped).app'"
    guard let first = spotlightPath(query) else {
      return nil
    }
    paths[name] = URL(fileURLWithPath: first)
    return paths[name]
  }

  /// Returns the path of the first item Spotlight finds for `query`, waiting for the search like `mdfind`.
  private static func spotlightPath(_ query: String) -> String? {
    guard let search = MDQueryCreate(kCFAllocatorDefault, query as CFString, nil, nil),
      MDQueryExecute(search, CFOptionFlags(kMDQuerySynchronous.rawValue)), MDQueryGetResultCount(search) > 0,
      let result = MDQueryGetResultAtIndex(search, 0)
    else {
      return nil
    }
    let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
    return MDItemCopyAttribute(item, kMDItemPath) as? String
  }

  private static func abort(_ message: String) {
    Output.log(message, level: "warning")
    Alert.show(message)
  }
}
