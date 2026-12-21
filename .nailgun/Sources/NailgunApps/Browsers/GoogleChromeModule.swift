import AppKit
import NailgunCore
import NailgunKit

/// What Google Chrome shares with the other modules: opening a URL there, which keeps its host there.
enum GoogleChrome {
  static let appName = "Google Chrome"
  static let bundleID = "com.google.Chrome"

  /// Hosts explicitly opened in Google Chrome with `open`, kept there until nailgun restarts.
  private(set) static var keptHosts: Set<String> = []

  /// Opens `url` in Google Chrome, and keeps its host there instead of moving it to the default browser.
  static func open(_ url: String) {
    if let host = BrowserTabs.host(url) {
      keptHosts.insert(host)
    }
    BrowserSupport.open(url, bundleID: bundleID)
  }
}

/// Google Chrome: its tabs move to the default browser, except the ones that only
/// work in Chrome.
package final class GoogleChromeModule: Module {
  package static let name = "google_chrome"

  private let context: ModuleContext
  private var mover: Debouncer?
  private var watcher: WindowWatcher?
  private var moving = false

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Registers `googleChrome.openActiveTabInDefaultBrowser`, the context provider, and starts moving the tabs.
  package func start() {
    context.automation.register("googleChrome.openActiveTabInDefaultBrowser") { _ in
      Self.openActiveTabInDefaultBrowser()
    }
    context.contexts.register(bundleID: GoogleChrome.bundleID) { _, _ in
      BrowserSupport.activeTab(appName: GoogleChrome.appName, bundleID: GoogleChrome.bundleID).map {
        AppContext(title: $0.title, url: $0.url)
      }
    }

    mover = Debouncer(
      delay: { [weak self] in self?.moveDelay ?? 0.5 }, action: { [weak self] in self?.moveTabsToDefaultBrowser() })
    watcher = WindowWatcher(bundleID: GoogleChrome.bundleID, firesOnCreate: false) { [weak self] in
      self?.mover?.start()
    }
    watcher?.start(appEvents: context.appEvents)
    context.appEvents.subscribe { [weak self] event, app in
      if event == .activated && app.bundleIdentifier == GoogleChrome.bundleID {
        self?.moveTabsToDefaultBrowser()
      }
    }
  }

  private var moveDelay: Double {
    return context.settings.value("chromeMoveDelay", as: Double.self) ?? 0.5
  }

  private var chromeOnlyHosts: [String] {
    return context.settings.value("chromeOnlyHosts", as: [String].self) ?? ["google.com"]
  }

  /// Returns the default browser, nil with a warning when it is Google Chrome itself.
  private static func otherDefaultBrowser(_ action: String) -> String? {
    let browser = BrowserSupport.defaultBrowserBundleID()
    guard let browser, browser.lowercased() != GoogleChrome.bundleID.lowercased() else {
      Output.log(
        "Default browser is '\(browser ?? "none")', not \(action) the Google Chrome tab.", level: "warning",
        logger: name)
      return nil
    }
    return browser
  }

  /// Opens the URL of the active tab in the default browser.
  static func openActiveTabInDefaultBrowser() {
    guard let browser = otherDefaultBrowser("opening") else {
      return
    }
    guard let tab = BrowserSupport.activeTab(appName: GoogleChrome.appName, bundleID: GoogleChrome.bundleID) else {
      Output.log("Could not get the URL of the active Google Chrome tab.", level: "error", logger: name)
      return
    }
    BrowserSupport.open(tab.url, bundleID: browser)
  }

  /// Moves every http(s) Google Chrome tab, across all windows, to the default browser, except tabs on
  /// `chromeOnlyHosts` and the hosts opened in Chrome on purpose.
  func moveTabsToDefaultBrowser() {
    guard let browser = Self.otherDefaultBrowser("moving"),
      BrowserSupport.runningApp(GoogleChrome.bundleID) != nil
    else {
      return
    }
    if moving {
      mover?.start()
      return
    }
    moving = true
    let hosts = BrowserTabs.stayingHosts(configured: chromeOnlyHosts, kept: GoogleChrome.keptHosts)
    BrowserSupport.queue.async {
      let result = Result { try AppsCommand.moveTabs(app: GoogleChrome.appName, stayingHosts: hosts) }
      DispatchQueue.main.async {
        self.moving = false
        switch result {
        case .failure(let error):
          Output.log("Could not get the URLs of the Google Chrome tabs: \(error)", level: "error", logger: Self.name)
        case .success(let urls):
          self.open(urls, in: browser)
        }
      }
    }
  }

  private func open(_ urls: [String], in browser: String) {
    if urls.isEmpty {
      Output.log("No Google Chrome tabs to move to the default browser.", logger: Self.name)
      return
    }
    Pasteboard.write(urls.joined(separator: "\n"), record: true)
    BrowserSupport.launchOrFocus(bundleID: browser) { ok in
      guard ok else {
        return
      }
      for url in urls {
        BrowserSupport.open(url, bundleID: browser)
      }
    }
  }
}
