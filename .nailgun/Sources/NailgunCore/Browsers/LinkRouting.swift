import Foundation

/// Google Meet links and the Meet app.
public enum GoogleMeetLinks {
  /// Chrome app ID of the Google Meet PWA.
  public static let appID = "kjgfgldnnfoeklkmfkjfagphfepbbdan"
  /// The Meet home page, where a new meeting starts.
  public static let homeURL = "https://meet.google.com/"

  /// Returns whether `url` is an http(s) URL on `meet.google.com`, ignoring the case of the host.
  public static func isMeetURL(_ url: String) -> Bool {
    return BrowserTabs.host(url) == "meet.google.com"
  }

  /// Returns the arguments asking Google Chrome to launch the Meet app at `url`. Opening the URL with the app bundle
  /// would drop it and show the Meet home page.
  public static func launchArguments(appID: String = GoogleMeetLinks.appID, url: String) -> [String] {
    return ["--app-id=" + appID, "--app-launch-url-for-shortcuts-menu-item=" + url]
  }

  /// Returns how to open `url` in the Meet app: handing its launch arguments to the running Google Chrome, or launching
  /// Chrome with them through Launch Services, so it is not a child of nailgun, killed with it by launchd.
  public static func launch(url: String, chromeRunning: Bool) -> GoogleMeetLaunch {
    let arguments = launchArguments(url: url)
    return chromeRunning ? .handOff(arguments) : .launchChrome(arguments)
  }
}

/// How a URL is opened in the Google Meet app.
public enum GoogleMeetLaunch: Equatable, Sendable {
  /// Run Chrome's executable with the arguments, which hands them to the running Chrome and exits.
  case handOff([String])
  /// Launch Chrome with the arguments through Launch Services.
  case launchChrome([String])
}

/// Zoom links and the Zoom app.
public enum ZoomLinks {
  public static let bundleID = "us.zoom.xos"

  /// Returns whether `host` is `zoom.us` or one of its subdomains, ignoring the case.
  public static func isZoomHost(_ host: String) -> Bool {
    let host = host.lowercased()
    return host == "zoom.us" || host.hasSuffix(".zoom.us")
  }

  /// Converts a `https://xxxx.zoom.us/j/000000000000?pwd=...` URL to a `zoommtg://` deep link, with the query string
  /// `encodedParams`.
  public static func deepLink(url: String, encodedParams: String) -> String {
    let meetingID = url.firstMatch(of: /zoom.us\/j\/(\d+)/).map { String($0.output.1) } ?? ""
    return "zoommtg://zoom.us/join?confno=" + meetingID + "&" + encodedParams
  }
}

/// Where an http(s) URL sent to nailgun is opened.
public enum LinkRoute: Equatable, Sendable {
  /// A local file, e.g. `file:///tmp/a.html`, opened with its default app.
  case file(String)
  /// The Google Meet app.
  case meet(String)
  /// The app with `bundleID`, given `url`, which can be a deep link.
  case open(bundleID: String, url: String)
}

/// Picks the app opening a URL: Meet, Zoom and Slack deep links, Brave by
/// default, and Brave again when the same URL comes twice in a row.
public struct LinkRouting: Sendable {
  public static let defaultBundleID = "com.brave.Browser"
  public static let slackBundleID = "com.tinyspeck.slackmacgap"

  /// The previous URL routed, not counting the repeats.
  public private(set) var lastURL: String?

  public init() {}

  /// Returns where to open `fullURL` of `host`, nil for an URL pointing to a file. `slackDeepLink(url, encodedParams)`
  /// gives the `slack://` link of a Slack message URL, nil when it cannot.
  public mutating func route(
    _ fullURL: String, host: String?, slackDeepLink: (String, String) -> String?
  ) -> LinkRoute {
    if lastURL == fullURL {
      return .open(bundleID: Self.defaultBundleID, url: fullURL)
    }
    lastURL = fullURL

    guard let host else {
      return .file(Self.fileURL(fullURL))
    }
    let params = Self.encodedParams(fullURL)
    if GoogleMeetLinks.isMeetURL(fullURL) {
      return .meet(fullURL)
    }
    if ZoomLinks.isZoomHost(host) {
      return .open(bundleID: ZoomLinks.bundleID, url: ZoomLinks.deepLink(url: fullURL, encodedParams: params))
    }
    if Self.isSlackMessageURL(fullURL), let link = slackDeepLink(fullURL, params) {
      return .open(bundleID: Self.slackBundleID, url: link)
    }
    return .open(bundleID: Self.defaultBundleID, url: fullURL)
  }

  /// Returns what follows the last `?` of `url`, empty without one.
  public static func encodedParams(_ url: String) -> String {
    guard let mark = url.lastIndex(of: "?") else {
      return ""
    }
    return String(url[url.index(after: mark)...])
  }

  /// Returns whether `url` is a link to a Slack message.
  public static func isSlackMessageURL(_ url: String) -> Bool {
    return url.contains(/https:\/\/.*.slack.com\/archives\/.*/)
  }

  /// Returns `url` with its `http:a/` or `http:b/` prefix, how macOS hands over files, replaced by `file://`.
  public static func fileURL(_ url: String) -> String {
    return url.replacing(/^http:[ab]\//, with: "file://")
  }
}
