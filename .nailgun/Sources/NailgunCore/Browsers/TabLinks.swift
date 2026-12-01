import Foundation

/// Picks the active tab URLs to add to the clipboard history: those starting with one of `prefixes`, once per visit,
/// as the window watcher fires on every title change, e.g. of a background Slack tab.
public struct TabLinks: Sendable {
  public var prefixes: [String]
  private var lastURL: String?

  public init(prefixes: [String]) {
    self.prefixes = prefixes
  }

  /// Returns whether `url`, the URL of the active tab, should be recorded: it matches and is not the one seen last.
  public mutating func accept(_ url: String) -> Bool {
    if url == lastURL {
      return false
    }
    lastURL = url
    return prefixes.contains { url.hasPrefix($0) }
  }
}
