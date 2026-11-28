import Foundation

/// A browser tab, located by its window and tab indexes, starting at 1 like in AppleScript.
public struct BrowserTab: Equatable, Sendable {
  public var window: Int
  public var index: Int
  public var title: String
  public var url: String

  public init(window: Int, index: Int, title: String, url: String) {
    self.window = window
    self.index = index
    self.title = title
    self.url = url
  }
}

/// Matches tabs by title substrings or URL prefixes.
public struct TabMatcher: Equatable, Sendable, Codable {
  public var titles: [String]
  public var urlPrefixes: [String]

  public init(titles: [String] = [], urlPrefixes: [String] = []) {
    self.titles = titles
    self.urlPrefixes = urlPrefixes
  }

  private enum CodingKeys: String, CodingKey {
    case titles, urlPrefixes
  }

  /// Decodes `titles` and `urlPrefixes`, missing or empty ones included, e.g. `{}`.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    titles = (try? container.decodeIfPresent([String].self, forKey: .titles)) ?? []
    urlPrefixes = (try? container.decodeIfPresent([String].self, forKey: .urlPrefixes)) ?? []
  }

  /// Returns whether `tab` has one of the title substrings or URL prefixes.
  public func matches(_ tab: BrowserTab) -> Bool {
    return titles.contains { tab.title.contains($0) } || urlPrefixes.contains { tab.url.hasPrefix($0) }
  }
}

/// Picks the browser tabs to close or move.
public enum BrowserTabs {
  /// Returns the tabs matched by `matchers`, by matcher name, the first name in order matching a tab, and the tabs to
  /// close, last first in each window so the indexes of the others do not change.
  public static func matching(_ tabs: [BrowserTab], matchers: [String: TabMatcher]) -> (
    matched: [String: [String]], close: [BrowserTab]
  ) {
    let names = matchers.keys.sorted()
    var matched = Dictionary(uniqueKeysWithValues: names.map { ($0, [String]()) })
    var close: [BrowserTab] = []
    for tab in tabs {
      guard let name = names.first(where: { matchers[$0]!.matches(tab) }) else {
        continue
      }
      matched[name]!.append(tab.url)
      close.append(tab)
    }
    return (matched, closingOrder(close))
  }

  /// Returns the host of an http(s) `url`, lowercased, nil for other URLs.
  public static func host(_ url: String) -> String? {
    guard let match = url.firstMatch(of: /^(?i:https?):\/\/([^\/?#:]+)/) else {
      return nil
    }
    return String(match.output.1).lowercased()
  }

  /// Returns whether `url` stays in its browser: it is not http(s), or its host is one of `hosts` or a subdomain.
  public static func stays(_ url: String, hosts: [String]) -> Bool {
    guard let host = host(url) else {
      return true
    }
    return hosts.contains { host == $0.lowercased() || host.hasSuffix("." + $0.lowercased()) }
  }

  /// Returns the URLs of the tabs to move out of the browser, in window and tab order, and the tabs to close.
  public static func moving(_ tabs: [BrowserTab], stayingHosts: [String]) -> (urls: [String], close: [BrowserTab]) {
    let moved = tabs.filter { !stays($0.url, hosts: stayingHosts) }
    return (moved.map(\.url), closingOrder(moved))
  }

  /// Returns `tabs` ordered by window, the last tab of each window first.
  static func closingOrder(_ tabs: [BrowserTab]) -> [BrowserTab] {
    return tabs.sorted { $0.window != $1.window ? $0.window < $1.window : $0.index > $1.index }
  }
}
