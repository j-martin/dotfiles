import AppKit
import ApplicationServices
import NailgunCore
import NailgunKit

/// Brave: Slack tab shortcuts, the sign in button, the active tab
/// opened in other browsers or copied as a Markdown link, and tabs that only work elsewhere moved to Google Chrome or
/// the Google Meet app. The GitHub pages visited are added to the clipboard history, below its latest entry.
package final class BraveModule: Module {
  package static let name = "brave"
  static let appName = "Brave Browser"
  static let bundleID = "com.brave.Browser"
  /// Moves the tabs, apart from `BrowserSupport.queue`, so another hung Brave job never holds a meeting tab back.
  private static let moveQueue = DispatchQueue(label: "nailgun.brave.move-tabs", qos: .userInitiated)
  /// Seconds each Apple Event moving the tabs waits for Brave, which can hang on a busy tab.
  private static let moveTimeout = 10
  /// Seconds before moving the tabs again after Brave did not answer, at most `moveRetries` times in a row.
  private static let moveRetryDelay = 5.0
  private static let moveRetries = 3

  private let context: ModuleContext
  private var mover: Debouncer?
  private var watcher: WindowWatcher?
  private var moving = false
  private var failedMoves = 0
  private var linkRecorder: Debouncer?
  private var tabLinks = TabLinks(prefixes: [])

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Registers the `brave.*` actions, the context provider, and starts moving the tabs.
  package func start() {
    let automation = context.automation
    automation.register("brave.slackReactionEmoji") { arguments in
      guard let chars = arguments.first?.string else {
        return
      }
      Self.slackReactionEmoji(chars)
    }
    automation.register("brave.slackQuickSwitcher") { [weak self] _ in self?.slackQuickSwitcher() }
    automation.register("brave.slackUnread") { [weak self] _ in self?.slackUnread() }
    automation.register("brave.openOmni") { _ in Self.openOmni() }
    automation.register("brave.clickSignIn") { [weak self] _ in self?.clickSignIn() }
    automation.register("brave.openActiveTabInSafari") { _ in
      Self.openActiveTab { BrowserSupport.open($0, bundleID: SafariModule.bundleID) }
    }
    automation.register("brave.openActiveTabInChrome") { _ in Self.openActiveTab { GoogleChrome.open($0) } }
    automation.register("brave.copyActiveTabAsMarkdownLink") { _ in Self.copyActiveTabAsMarkdownLink() }
    automation.register("brave.moveTabs") { [weak self] _ in self?.moveTabs() }

    context.contexts.register(bundleID: Self.bundleID) { _, _ in
      BrowserSupport.activeTab(appName: Self.appName, bundleID: Self.bundleID).map {
        AppContext(title: $0.title, url: $0.url)
      }
    }

    mover = Debouncer(delay: { [weak self] in self?.moveDelay ?? 0.5 }, action: { [weak self] in self?.moveTabs() })
    linkRecorder = Debouncer(delay: { 1 }, action: { [weak self] in self?.recordActiveTabLink() })
    watcher = WindowWatcher(bundleID: Self.bundleID, firesOnCreate: true) { [weak self] in
      self?.mover?.start()
      self?.linkRecorder?.start()
    }
    watcher?.start(appEvents: context.appEvents)
  }

  // MARK: Settings

  private var moveDelay: Double {
    return context.settings.value("braveMoveDelay", as: Double.self) ?? 0.5
  }

  private var slackTab: String {
    return context.settings.value("braveSlackTab", as: String.self) ?? " Alloy Slack"
  }

  private func list(_ key: String, default value: [String]) -> [String] {
    return context.settings.value(key, as: [String].self) ?? value
  }

  // MARK: Slack

  /// Activates the first Brave tab whose title contains `name`, then calls `completion` with whether Brave is
  /// frontmost in time. Does not activate Brave when it is not responding.
  func activateTab(_ name: String, completion: @escaping (Bool) -> Void) {
    if let app = BrowserSupport.runningApp(Self.bundleID), !Accessibility.isResponsive(pid: app.processIdentifier) {
      BrowserSupport.abort("\(Self.appName) is not responding, aborted")
      completion(false)
      return
    }
    BrowserSupport.queue.async {
      do {
        _ = try AppsCommand.activateTab(app: Self.appName, title: name)
      } catch {
        Output.log("Could not activate the tab \(name): \(error)", level: "error", logger: Self.name)
      }
      DispatchQueue.main.async {
        BrowserSupport.waitUntilFrontmost(
          Self.bundleID, name: Self.appName, deadline: Date().addingTimeInterval(AppSwitcher.launchTimeout)
        ) { ok in
          if ok, let app = BrowserSupport.runningApp(Self.bundleID) {
            Window.all(pid: app.processIdentifier).first { $0.title.contains(name) }?.focus()
          }
          completion(ok)
        }
      }
    }
  }

  /// Opens the Slack quick switcher of the Slack tab.
  func slackQuickSwitcher() {
    activateTab(slackTab) { ok in
      guard ok else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
        KeyPoster.press(BraveKeys.k, flags: .maskCommand)
      }
    }
  }

  /// Opens the unread messages of the Slack tab.
  func slackUnread() {
    activateTab(slackTab) { ok in
      guard ok else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
        KeyPoster.press(BraveKeys.a, flags: [.maskCommand, .maskShift])
      }
    }
  }

  /// Reacts to the hovered Slack message with the first emoji matching `chars`.
  static func slackReactionEmoji(_ chars: String) {
    KeyPoster.press(BraveKeys.backslash, flags: [.maskCommand, .maskShift])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
      for character in chars {
        if let code = KeyCodes.code(for: String(character)) {
          KeyPoster.press(CGKeyCode(code))
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        KeyPoster.press(BraveKeys.returnKey)
      }
    }
  }

  /// Opens the tab search.
  static func openOmni() {
    AppSwitcher.launchOrCycleFocus(appName) { ok in
      guard ok else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
        KeyPoster.press(BraveKeys.o, flags: .maskShift)
      }
    }
  }

  // MARK: Sign in

  /// Presses the "Sign in" or "Log in" button of the focused Brave window, for forms that ignore the return key.
  func clickSignIn() {
    guard let app = BrowserSupport.runningApp(Self.bundleID) else {
      return
    }
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(appElement, 1)
    guard let window: AXUIElement = Accessibility.value(appElement, kAXFocusedWindowAttribute) else {
      Output.log("No focused Brave window to sign in from.", level: "warning", logger: Self.name)
      return
    }
    // Chromium only exposes its web page accessibility tree once asked to, and builds it after the first request.
    let wasEnabled = (Accessibility.value(appElement, "AXManualAccessibility") as Bool?) == true
    AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    let attempts = wasEnabled ? 1 : 3
    BrowserSupport.queue.async {
      var button: AXUIElement?
      for attempt in 0..<attempts {
        button = BrowserSupport.findElement(in: window, matching: Self.isSignInButton)
        if button != nil {
          break
        }
        if attempt < attempts - 1 {
          Thread.sleep(forTimeInterval: 0.5)
        }
      }
      DispatchQueue.main.async {
        guard let button else {
          Output.log("No sign in button found in the focused Brave window.", level: "warning", logger: Self.name)
          return
        }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
      }
    }
  }

  private static func isSignInButton(_ element: AXUIElement) -> Bool {
    return SignInButton.matches(
      role: Accessibility.value(element, kAXRoleAttribute),
      title: Accessibility.value(element, kAXTitleAttribute),
      description: Accessibility.value(element, kAXDescriptionAttribute))
  }

  // MARK: Active tab

  /// Calls `open` with the URL of the active tab.
  static func openActiveTab(_ open: (String) -> Void) {
    guard let tab = BrowserSupport.activeTab(appName: appName, bundleID: bundleID) else {
      Output.log("Could not get the URL of the active \(appName) tab.", level: "error", logger: name)
      return
    }
    open(tab.url)
  }

  /// Copies the active tab to the clipboard as a Markdown link titled after the page title.
  static func copyActiveTabAsMarkdownLink() {
    guard let tab = BrowserSupport.activeTab(appName: appName, bundleID: bundleID) else {
      Output.log("Could not get the active \(appName) tab.", level: "error", logger: name)
      return
    }
    let link = Markdown.link(title: tab.title, url: tab.url)
    Pasteboard.write(link, record: true)
    Alert.show("Copied " + link)
  }

  // MARK: Clipboard links

  /// Adds the URL of the active tab to the clipboard history, below its latest entry so ⌘V still pastes what was
  /// copied, when it starts with one of `braveClipboardUrlPrefixes` and was not the active tab's URL last time; for a
  /// Google Groups page, the address of its group instead, an email clip (see `GoogleGroups`).
  func recordActiveTabLink() {
    tabLinks.prefixes = list("braveClipboardUrlPrefixes", default: ["https://github.com/"]) + [GoogleGroups.urlPrefix]
    BrowserSupport.queue.async {
      let tab = BrowserSupport.activeTab(appName: Self.appName, bundleID: Self.bundleID)
      DispatchQueue.main.async {
        guard let tab, self.tabLinks.accept(tab.url) else {
          return
        }
        let email = GoogleGroups.email(fromURL: tab.url)
        if email == nil, tab.url.hasPrefix(GoogleGroups.urlPrefix) {
          return
        }
        Output.log("Adding the visited page to the clipboard history: " + tab.url, level: "debug", logger: Self.name)
        self.context.clipboard.recordBelowLatest(
          ClipboardEntry(
            text: email ?? tab.url, date: Date(), app: Self.bundleID,
            source: ClipSource(title: tab.title, url: tab.url)))
      }
    }
  }

  // MARK: Moving tabs

  /// Closes the Brave tabs matching `braveChromeOnlyTitles` or `braveChromeOnlyUrlPrefixes`, and opens them in Google
  /// Chrome, and those matching `braveMeetUrlPrefixes`, and opens them in the Google Meet app. Runs in the
  /// background, and is retried after `braveMoveDelay` seconds when the previous run is still going, so tabs are
  /// never closed twice, and after `moveRetryDelay` seconds when Brave did not answer.
  func moveTabs() {
    guard BrowserSupport.runningApp(Self.bundleID) != nil else {
      return
    }
    if moving {
      mover?.start()
      return
    }
    moving = true
    let matchers = BrowserTabs.braveMatchers(
      chromeTitles: list("braveChromeOnlyTitles", default: ["Remediation page"]),
      chromeURLPrefixes: list(
        "braveChromeOnlyUrlPrefixes", default: ["https://access.workspace.google.com/remediate"]),
      meetURLPrefixes: list("braveMeetUrlPrefixes", default: ["https://meet.google.com/"]))
    Self.moveQueue.async {
      let result = Result {
        try AppsCommand.closeTabs(app: Self.appName, matchers: matchers, timeout: Self.moveTimeout)
      }
      DispatchQueue.main.async {
        self.moving = false
        switch result {
        case .failure(let error):
          Output.log("Could not get the URLs of the Brave tabs: \(error)", level: "error", logger: Self.name)
          self.retryMove()
        case .success(let closed):
          self.failedMoves = 0
          for url in closed["chrome"] ?? [] {
            Output.log("Moving to Google Chrome: " + url, logger: Self.name)
            GoogleChrome.open(url)
          }
          for url in closed["meet"] ?? [] {
            Output.log("Moving to Google Meet: " + url, logger: Self.name)
            GoogleMeet.open(url)
          }
        }
      }
    }
  }

  /// Moves the tabs again after `moveRetryDelay` seconds, unless it failed `moveRetries` times in a row: the next
  /// change of a Brave window title tries again.
  private func retryMove() {
    failedMoves += 1
    guard failedMoves <= Self.moveRetries else {
      failedMoves = 0
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.moveRetryDelay) { [weak self] in
      self?.moveTabs()
    }
  }
}

/// Virtual key codes posted by the browser modules.
private enum BraveKeys {
  static let a: CGKeyCode = 0
  static let k: CGKeyCode = 40
  static let o: CGKeyCode = 31
  static let backslash: CGKeyCode = 42
  static let returnKey: CGKeyCode = 36
}
