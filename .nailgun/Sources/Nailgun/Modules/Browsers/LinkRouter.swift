import AppKit
import NailgunCore

/// Opens the http(s) URLs sent to nailgun in the right app. Receiving URLs needs
/// nailgun to be a registered browser: its URL handler calls `LinkRouter.handle(_:)`, or runs the `links.open` action.
enum LinkRouter {
  /// Returns the `slack://` link of a Slack message URL and its query string, nil when it cannot. Set by the Slack
  /// module, e.g. `SlackLinks.deepLink`.
  static var slackDeepLink: (String, String) -> String? = { _, _ in nil }

  private static var routing = LinkRouting()

  /// Opens `urlString` in its desktop app when possible, e.g. Zoom, Slack and Google Meet, and in Brave otherwise.
  static func handle(_ urlString: String) {
    let host = URL(string: urlString)?.host
    Output.log("Opening \(urlString)", logger: "apps")
    let route = routing.route(urlString, host: host, slackDeepLink: slackDeepLink)
    switch route {
    case .file(let file):
      if let url = URL(string: file) {
        NSWorkspace.shared.open(url)
      }
    case .meet(let url):
      GoogleMeet.open(url)
    case .open(let bundleID, let url):
      if bundleID == LinkRouting.defaultBundleID && LinkRouting.isSlackMessageURL(urlString) {
        Output.log(
          "Could not infer the 'slack://' from the URL. Defaulting to your browser redirect.", level: "warning",
          logger: "apps")
      }
      BrowserSupport.launchOrFocus(bundleID: bundleID) { ok in
        if ok {
          BrowserSupport.open(url, bundleID: bundleID)
        }
      }
    }
  }
}

/// Registers `links.open`, which routes the URL it is given with `LinkRouter`.
final class LinksModule: Module {
  static let name = "links"

  private let context: ModuleContext

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("links.open") { arguments in
      guard let url = arguments.first?.string else {
        return
      }
      LinkRouter.handle(url)
    }
  }
}
