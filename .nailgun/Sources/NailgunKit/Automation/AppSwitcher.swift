import AppKit
import NailgunCore

/// Launches or focuses apps by name: a running app without windows is reopened, as from the Dock, e.g. the Finder opens
/// a new window, a frontmost app cycles to its next window, an app not answering is left alone, and the pointer goes back where it was in the window.
/// The Accessibility, Spotlight and window work runs on a background queue, so a slow app never blocks the main
/// thread; activating, launching and the completions happen on the main thread, where follow-up work continues.
package enum AppSwitcher {
  /// Seconds a running app has to become frontmost.
  package static let switchTimeout: TimeInterval = 2
  /// Seconds a launched app has to become frontmost.
  package static let launchTimeout: TimeInterval = 5
  /// Seconds before "Waiting for <app>…" shows, until the app is frontmost.
  static let waitingAlertDelay: TimeInterval = 1

  /// Where the state below is read and written, and the blocking calls are made.
  private static let queue = DispatchQueue(label: "nailgun.appswitcher", qos: .userInteractive)
  nonisolated(unsafe) private static var pointerPositions: [String: CGPoint] = [:]
  nonisolated(unsafe) private static var paths: [String: URL] = [:]

  /// Focuses the app `name`, or its next window when it is frontmost, then calls `completion` on the main thread with
  /// whether it is frontmost in time.
  package static func launchOrCycleFocus(_ name: String, completion: ((Bool) -> Void)? = nil) {
    queue.async {
      if let window = Window.focused() {
        pointerPositions[window.title] = currentPointer()
      }
      let frontmost = NSWorkspace.shared.frontmostApplication
      if let frontmost, displayName(frontmost) == name, !Window.all(pid: frontmost.processIdentifier).isEmpty {
        cycleWindows(of: frontmost)
        DispatchQueue.main.async { completion?(true) }
        return
      }
      DispatchQueue.main.async {
        launchOrFocus(name) { ok in
          if ok {
            queue.async { restorePointer() }
          }
          completion?(ok)
        }
      }
    }
  }

  /// Focuses the first of `names` running, else installed, else the last one, as `launchOrCycleFocus` does.
  package static func launchOrCycleFocus(firstOf names: [String]) {
    guard names.count > 1 else {
      names.first.map { launchOrCycleFocus($0) }
      return
    }
    queue.async {
      let name =
        names.first { running($0) != nil } ?? names.first { path(of: $0) != nil } ?? names[names.count - 1]
      DispatchQueue.main.async { launchOrCycleFocus(name) }
    }
  }

  /// Cycles through the running or installed apps of `names` (see `AppCycle.next`), launching the next installed app
  /// when it is not yet running, or cycling its windows when it is the only available app and already frontmost.
  static func launchOrCycleApps(_ names: [String]) {
    guard names.count > 1 else {
      names.first.map { launchOrCycleFocus($0) }
      return
    }
    queue.async {
      let frontmost = NSWorkspace.shared.frontmostApplication
      let frontmostNames = Set([frontmost?.localizedName, frontmost.flatMap(displayName)].compactMap { $0 })
      guard
        let target = AppCycle.next(
          in: names, frontmostNames: frontmostNames, isRunning: { running($0) != nil },
          isInstalled: { path(of: $0) != nil })
      else {
        return
      }
      DispatchQueue.main.async { launchOrCycleFocus(target) }
    }
  }

  /// Launches or focuses the app `name` unless it is not responding, then calls `completion` on the main thread with
  /// whether it is frontmost in time, showing an alert otherwise. "Waiting for <app>…" shows when it takes more than
  /// `waitingAlertDelay`, until then.
  package static func launchOrFocus(_ name: String, completion: ((Bool) -> Void)? = nil) {
    let waiting = WaitingAlert(message: "Waiting for \(name)…", delay: waitingAlertDelay)
    let done = { (ok: Bool) in
      waiting.finish()
      completion?(ok)
    }
    queue.async {
      if let app = running(name) {
        let responsive = Accessibility.isResponsive(pid: app.processIdentifier)
        let windowless = responsive && Window.all(pid: app.processIdentifier).isEmpty
        DispatchQueue.main.async {
          guard responsive else {
            waiting.finish()
            abort("\(name) is not responding, aborted")
            done(false)
            return
          }
          app.unhide()
          if windowless, let url = app.bundleURL {
            // Opening a running app reopens it, like clicking its Dock icon: e.g. the Finder opens a new window.
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
          } else {
            app.activate()
          }
          waitUntilFrontmost(name, deadline: Date().addingTimeInterval(switchTimeout), completion: done)
        }
        return
      }
      let url = path(of: name)
      DispatchQueue.main.async {
        guard let url else {
          waiting.finish()
          abort("\(name) not found")
          done(false)
          return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
          DispatchQueue.main.async {
            if let error {
              waiting.finish()
              abort("Could not open \(name): \(error.localizedDescription)")
              done(false)
              return
            }
            waitUntilFrontmost(name, deadline: Date().addingTimeInterval(launchTimeout), completion: done)
          }
        }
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
      completion?(false)
      abort("\(name) did not come to the front, aborted")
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

  /// Returns the app bundle named `name`, in the usual directories, including the web apps of `~/Applications`, then
  /// through Spotlight. Blocks on Spotlight: in the daemon, only call it on the switcher's queue.
  package static func path(of name: String) -> URL? {
    if let cached = paths[name], FileManager.default.fileExists(atPath: cached.path) {
      return cached
    }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    var directories = [
      "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
      "/System/Library/CoreServices", "\(home)/Applications",
    ]
    for directory in ["/Applications", "\(home)/Applications"] {
      let children = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
      directories += children.filter { !$0.hasSuffix(".app") && !$0.hasPrefix(".") }.map { "\(directory)/\($0)" }
    }
    for directory in directories {
      let candidate = "\(directory)/\(name).app"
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

/// An alert shown once `delay` passed, until `finish`, e.g. while an app takes long to come to the front. Main thread
/// only.
private final class WaitingAlert {
  private var shown: Alert?
  private var pending: DispatchWorkItem?

  init(message: String, delay: TimeInterval) {
    let item = DispatchWorkItem { [weak self] in
      self?.shown = Alert.show(message, seconds: 60)
    }
    pending = item
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
  }

  /// Closes the alert, or keeps it from showing.
  func finish() {
    pending?.cancel()
    pending = nil
    shown?.close()
    shown = nil
  }
}
