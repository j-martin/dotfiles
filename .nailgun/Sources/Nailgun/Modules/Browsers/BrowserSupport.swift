import AppKit
import ApplicationServices
import NailgunCore
import NailgunKit

/// What the browser modules share: the default browser, opening URLs, the active tab and focusing a browser.
enum BrowserSupport {
  /// Runs the Apple Events looping over all tabs, which are too slow for the main thread.
  static let queue = DispatchQueue(label: "nailgun.browsers")

  /// Returns the bundle ID of the app opening http URLs.
  static func defaultBrowserBundleID() -> String? {
    guard let probe = URL(string: "http://example.com"),
      let appURL = NSWorkspace.shared.urlForApplication(toOpen: probe)
    else {
      return nil
    }
    return Bundle(url: appURL)?.bundleIdentifier
  }

  /// Returns the running app with `bundleID`.
  static func runningApp(_ bundleID: String) -> NSRunningApplication? {
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
  }

  /// Returns the title and URL of the active tab of the browser, nil when it is not running, not responding or has no
  /// window.
  static func activeTab(appName: String, bundleID: String) -> (title: String, url: String)? {
    guard let app = runningApp(bundleID), Accessibility.isResponsive(pid: app.processIdentifier) else {
      return nil
    }
    do {
      guard let tab = try AppsCommand.tab(app: appName), let url = tab["url"] else {
        return nil
      }
      return (tab["title"] ?? "", url)
    } catch {
      Output.log("Could not get the active \(appName) tab: \(error)", level: "error", logger: "browsers")
      return nil
    }
  }

  /// Opens `url` with the app `bundleID`.
  static func open(_ url: String, bundleID: String) {
    guard let target = URL(string: url),
      let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    else {
      Output.log("Could not open \(url) with \(bundleID)", level: "error", logger: "browsers")
      return
    }
    NSWorkspace.shared.open([target], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration()) {
      _, error in
      if let error {
        Output.log("Could not open \(url) with \(bundleID): \(error)", level: "error", logger: "browsers")
      }
    }
  }

  /// Launches or focuses the app `bundleID` unless it is not responding, then calls `completion` with whether it is
  /// frontmost in time, showing an alert otherwise.
  static func launchOrFocus(bundleID: String, completion: @escaping (Bool) -> Void) {
    if let app = runningApp(bundleID) {
      let name = app.localizedName ?? bundleID
      guard Accessibility.isResponsive(pid: app.processIdentifier) else {
        abort("\(name) is not responding, aborted")
        completion(false)
        return
      }
      app.unhide()
      app.activate()
      waitUntilFrontmost(
        bundleID, name: name, deadline: Date().addingTimeInterval(AppSwitcher.switchTimeout), completion: completion)
      return
    }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
      abort("\(bundleID) not found")
      completion(false)
      return
    }
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      DispatchQueue.main.async {
        if let error {
          abort("Could not open \(bundleID): \(error.localizedDescription)")
          completion(false)
          return
        }
        waitUntilFrontmost(
          bundleID, name: bundleID, deadline: Date().addingTimeInterval(AppSwitcher.launchTimeout),
          completion: completion)
      }
    }
  }

  /// Calls `completion` with whether the app `bundleID` is frontmost within the `deadline`, showing an alert when not.
  static func waitUntilFrontmost(
    _ bundleID: String, name: String, deadline: Date, completion: @escaping (Bool) -> Void
  ) {
    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID {
      completion(true)
      return
    }
    if Date() > deadline {
      abort("\(name) did not come to the front, aborted")
      completion(false)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
      waitUntilFrontmost(bundleID, name: name, deadline: deadline, completion: completion)
    }
  }

  /// Returns the first accessibility element below `root`, breadth first, matching `predicate`, looking at no more than
  /// `limit` elements.
  static func findElement(
    in root: AXUIElement, limit: Int = 20_000, matching predicate: (AXUIElement) -> Bool
  ) -> AXUIElement? {
    var queue = [root]
    var index = 0
    while index < queue.count, index < limit {
      let element = queue[index]
      index += 1
      if predicate(element) {
        return element
      }
      queue += Accessibility.value(element, kAXChildrenAttribute) as [AXUIElement]? ?? []
    }
    return nil
  }

  /// Logs `message` and shows it as an alert.
  static func abort(_ message: String) {
    Output.log(message, level: "warning", logger: "browsers")
    Alert.show(message)
  }
}

/// Calls its action `delay` seconds after the last `start()`.
final class Debouncer {
  private let delay: () -> TimeInterval
  private let action: () -> Void
  private var pending: DispatchWorkItem?

  init(delay: @escaping () -> TimeInterval, action: @escaping () -> Void) {
    self.delay = delay
    self.action = action
  }

  /// Schedules the action, replacing the one scheduled.
  func start() {
    pending?.cancel()
    let item = DispatchWorkItem { [weak self] in
      self?.pending = nil
      self?.action()
    }
    pending = item
    DispatchQueue.main.asyncAfter(deadline: .now() + delay(), execute: item)
  }
}

/// Calls its handler when a window of the app is created, when `firesOnCreate`, and when the title of one changes,
/// since the title of a browser window follows its active tab.
final class WindowWatcher {
  private let bundleID: String
  private let firesOnCreate: Bool
  private let handler: () -> Void
  private var observer: AXObserver?

  init(bundleID: String, firesOnCreate: Bool, handler: @escaping () -> Void) {
    self.bundleID = bundleID
    self.firesOnCreate = firesOnCreate
    self.handler = handler
  }

  deinit {
    detach()
  }

  /// Watches the app when it is running, and each time it launches.
  func start(appEvents: AppEvents) {
    if let app = BrowserSupport.runningApp(bundleID) {
      attach(to: app)
    }
    appEvents.subscribe { [weak self] event, app in
      guard let self, app.bundleIdentifier == self.bundleID else {
        return
      }
      switch event {
      case .launched: self.attach(to: app)
      case .terminated: self.detach()
      default: break
      }
    }
  }

  fileprivate func windowCreated(_ window: AXUIElement) {
    watchTitle(of: window)
    if firesOnCreate {
      handler()
    }
  }

  fileprivate func titleChanged() {
    handler()
  }

  private func attach(to app: NSRunningApplication) {
    detach()
    let callback: AXObserverCallback = { _, element, notification, refcon in
      guard let refcon else {
        return
      }
      let watcher = Unmanaged<WindowWatcher>.fromOpaque(refcon).takeUnretainedValue()
      if notification as String == kAXWindowCreatedNotification {
        watcher.windowCreated(element)
      } else {
        watcher.titleChanged()
      }
    }
    var created: AXObserver?
    guard AXObserverCreate(app.processIdentifier, callback, &created) == .success, let created else {
      Output.log("Could not watch the windows of \(bundleID)", level: "warning", logger: "browsers")
      return
    }
    observer = created
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 1)
    AXObserverAddNotification(
      created, element, kAXWindowCreatedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    for window in Accessibility.value(element, kAXWindowsAttribute) as [AXUIElement]? ?? [] {
      watchTitle(of: window)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
  }

  private func watchTitle(of window: AXUIElement) {
    guard let observer else {
      return
    }
    AXObserverAddNotification(
      observer, window, kAXTitleChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
  }

  private func detach() {
    if let observer {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
    observer = nil
  }
}
