import NailgunCore
import NailgunKit

/// Safari.
package final class SafariModule: Module {
  package static let name = "safari"
  static let appName = "Safari"
  static let bundleID = "com.apple.Safari"

  private let context: ModuleContext

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Registers `safari.openActiveTabInDefaultBrowser` and the context provider.
  package func start() {
    context.automation.register("safari.openActiveTabInDefaultBrowser") { _ in
      Self.openActiveTabInDefaultBrowser()
    }
    context.contexts.register(bundleID: Self.bundleID) { _, _ in
      BrowserSupport.activeTab(appName: Self.appName, bundleID: Self.bundleID).map {
        AppContext(title: $0.title, url: $0.url)
      }
    }
  }

  /// Opens the URL of the active tab in the default browser.
  static func openActiveTabInDefaultBrowser() {
    let browser = BrowserSupport.defaultBrowserBundleID()
    guard let browser, browser.lowercased() != bundleID.lowercased() else {
      Output.log(
        "Default browser is '\(browser ?? "none")', not opening the Safari tab.", level: "warning", logger: name)
      return
    }
    guard let tab = BrowserSupport.activeTab(appName: appName, bundleID: bundleID) else {
      Output.log("Could not get the URL of the active Safari tab.", level: "error", logger: name)
      return
    }
    BrowserSupport.open(tab.url, bundleID: browser)
  }
}
