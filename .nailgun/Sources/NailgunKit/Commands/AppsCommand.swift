import Foundation
import NailgunCore

/// `nailgun apps browser|finder ...`: scripts apps with Apple Events, printing JSON.
package enum AppsCommand {
  static let usage = """
    Usage:
      nailgun apps browser tab <app>                    Print the {title, url} of the active tab
      nailgun apps browser activate-tab <app> <title>   Activate the app and the first tab whose title has it
      nailgun apps browser close-tabs <app> <matchers>  Close the tabs matched by {name: {titles, urlPrefixes}}
      nailgun apps browser move-tabs <app> <hosts>      Close the http(s) tabs not on the hosts, printing their URLs
      nailgun apps browser run-js <app> <javascript>    Run JavaScript in every tab, printing {count, error}
      nailgun apps finder selection                     Print the {title, url} of the first selected file
      nailgun apps finder directory                        Print the directory of the front window, or the desktop
    Safari is scripted as Safari, other browsers as Chromium.
    """

  /// Runs the `browser` or `finder` subcommand in `arguments`.
  package static func run(_ arguments: [String]) {
    do {
      switch (arguments.first, arguments.dropFirst().first) {
      case ("browser", "tab") where arguments.count == 3:
        try printJSON(tab(app: arguments[2]))
      case ("browser", "activate-tab") where arguments.count == 4:
        try printJSON(["found": activateTab(app: arguments[2], title: arguments[3])])
      case ("browser", "close-tabs") where arguments.count == 4:
        let matchers = try JSONDecoder().decode([String: TabMatcher].self, from: Data(arguments[3].utf8))
        try printJSON(closeTabs(app: arguments[2], matchers: matchers))
      case ("browser", "move-tabs") where arguments.count == 4:
        let hosts = try JSONDecoder().decode([String].self, from: Data(arguments[3].utf8))
        try printJSON(moveTabs(app: arguments[2], stayingHosts: hosts))
      case ("browser", "run-js") where arguments.count == 4:
        try printJSON(runJavaScript(app: arguments[2], source: arguments[3]))
      case ("finder", "selection"):
        try printJSON(finderSelection())
      case ("finder", "folder"):
        try printJSON(finderDirectory())
      default:
        fail(usage)
      }
    } catch {
      fail("\(error)")
    }
  }

  static func printJSON(_ value: Any?) throws {
    let data = try JSONSerialization.data(
      withJSONObject: value ?? NSNull(), options: [.fragmentsAllowed, .withoutEscapingSlashes])
    print(String(decoding: data, as: UTF8.self))
  }

  static func isSafari(_ app: String) -> Bool {
    return app.lowercased() == "safari" || app.lowercased() == "com.apple.safari"
  }

  /// Returns the `tell application` target of `app`, a name or a bundle ID.
  static func target(_ app: String) -> String {
    let isBundleID = app.contains(".") && !app.contains(" ")
    return "application " + (isBundleID ? "id " : "") + AppleScript.literal(app)
  }

  package static func tab(app: String) throws -> [String: String]? {
    let properties = isSafari(app) ? "{name, URL} of current tab" : "{title, URL} of active tab"
    let tab = try AppleScript.run("tell \(target(app)) to tell front window to get \(properties)") as? [Any?]
    guard let tab, tab.count == 2 else {
      return nil
    }
    return ["title": AppleScript.string(tab[0]), "url": AppleScript.string(tab[1])]
  }

  /// Returns every tab of every window of `app`, each Apple Event failing after `timeout` seconds when set.
  package static func tabs(app: String, timeout: Int? = nil) throws -> [BrowserTab] {
    let title = isSafari(app) ? "name" : "title"
    let count =
      try AppleScript.run(AppleScriptSource.withTimeout("tell \(target(app)) to count windows", seconds: timeout))
      as? Int ?? 0
    var tabs: [BrowserTab] = []
    for window in stride(from: 1, through: count, by: 1) {
      let values =
        try AppleScript.run(
          AppleScriptSource.withTimeout(
            "tell \(target(app)) to get {\(title), URL} of every tab of window \(window)", seconds: timeout)) as? [Any?]
      let titles = values?.first as? [Any?] ?? []
      let urls = values?.last as? [Any?] ?? []
      for (index, (title, url)) in zip(titles, urls).enumerated() {
        tabs.append(
          BrowserTab(
            window: window, index: index + 1, title: AppleScript.string(title), url: AppleScript.string(url)))
      }
    }
    return tabs
  }

  static func close(_ tabs: [BrowserTab], app: String, timeout: Int? = nil) throws {
    for tab in tabs {
      try AppleScript.run(
        AppleScriptSource.withTimeout(
          "tell \(target(app)) to close tab \(tab.index) of window \(tab.window)", seconds: timeout))
    }
  }

  package static func activateTab(app: String, title: String) throws -> Bool {
    try AppleScript.run("tell \(target(app)) to activate")
    guard let tab = try tabs(app: app).first(where: { $0.title.contains(title) }) else {
      return false
    }
    let property = isSafari(app) ? "current tab" : "active tab index"
    let value = isSafari(app) ? "tab \(tab.index) of window \(tab.window)" : "\(tab.index)"
    try AppleScript.run("tell \(target(app)) to set \(property) of window \(tab.window) to \(value)")
    return true
  }

  /// Closes the tabs of `app` matching `matchers`, returning their URLs by matcher name, each Apple Event failing after
  /// `timeout` seconds when set.
  package static func closeTabs(app: String, matchers: [String: TabMatcher], timeout: Int? = nil) throws -> [String:
    [String]]
  {
    let (matched, closing) = BrowserTabs.matching(try tabs(app: app, timeout: timeout), matchers: matchers)
    try close(closing, app: app, timeout: timeout)
    return matched
  }

  package static func moveTabs(app: String, stayingHosts: [String]) throws -> [String] {
    let (urls, closing) = BrowserTabs.moving(try tabs(app: app), stayingHosts: stayingHosts)
    try close(closing, app: app)
    return urls
  }

  /// Runs `source` in every tab, or in `only`, but those `skip` says, returning the sum of the numbers it returned, the last error,
  /// and the URLs of the tabs that failed (`failed`). Stops at the first error saying JavaScript from Apple Events is
  /// turned off. With a `timeout`, a tab not answering within that many seconds fails, e.g. one the browser put to sleep.
  package static func runJavaScript(
    app: String, source: String, timeout: Int? = nil, in only: [BrowserTab]? = nil,
    skip: (BrowserTab) -> Bool = { _ in false }
  ) throws -> [String: Any] {
    var count = 0
    var lastError: String? = nil
    var failed: [String] = []
    for tab in try only ?? tabs(app: app) where !skip(tab) {
      do {
        let location = "tab \(tab.index) of window \(tab.window)"
        let script =
          isSafari(app)
          ? "do JavaScript \(AppleScript.literal(source)) in \(location)"
          : "execute \(location) javascript \(AppleScript.literal(source))"
        let command = "tell \(target(app)) to \(script)"
        let result = try AppleScript.run(AppleScriptSource.withTimeout(command, seconds: timeout))
        count += (result as? Int) ?? Int((result as? Double) ?? 0)
      } catch {
        lastError = "\(error)"
        if lastError!.contains("turned off") {
          break
        }
        failed.append(tab.url)
      }
    }
    var result: [String: Any] = ["count": count, "failed": failed]
    result["error"] = lastError
    return result
  }

  package static func finderSelection() throws -> [String: String]? {
    let file =
      try AppleScript.run(
        """
        tell application "Finder"
          try
            set f to item 1 of (get selection)
          on error
            return missing value
          end try
          return {name of f, URL of f}
        end tell
        """) as? [Any?]
    guard let file, file.count == 2 else {
      return nil
    }
    return ["title": AppleScript.string(file[0]), "url": AppleScript.string(file[1])]
  }

  /// Returns the directory of the front Finder window, or the desktop without windows, with a trailing `/`.
  package static func finderDirectory() throws -> String? {
    let path =
      try AppleScript.run(
        """
        tell application "Finder"
          if (count of Finder windows) > 0 then
            return POSIX path of (target of front Finder window as alias)
          end if
          return POSIX path of (desktop as alias)
        end tell
        """) as? String
    guard let path, !path.isEmpty else {
      return nil
    }
    return path.hasSuffix("/") ? path : path + "/"
  }
}
