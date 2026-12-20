import Foundation

/// Links of known sources (Slack, Confluence, Granola, Google Docs, ...) found in tickets and PRs, which become a
/// space's contexts.
public enum ContextLinks {
  /// Returns the URLs in `text`, each once, in order, without trailing punctuation.
  public static func urls(in text: String) -> [String] {
    var urls: [String] = []
    for match in text.matches(of: /https?:\/\/[^\s<>()\[\]"'`|\\]+/) {
      var url = String(match.0)
      while let last = url.last, ".,;:!?*_".contains(last) {
        url.removeLast()
      }
      if !urls.contains(url) {
        urls.append(url)
      }
    }
    return urls
  }

  /// Returns whether `url` comes from one of `sources`: a host, matching its subdomains, optionally followed by a path
  /// prefix, e.g. `atlassian.net/wiki`.
  public static func isKnown(_ url: String, sources: [String]) -> Bool {
    guard let parsed = URL(string: url), let host = parsed.host?.lowercased() else {
      return false
    }
    return sources.contains { source in
      let parts = source.lowercased().split(separator: "/", maxSplits: 1).map(String.init)
      guard let domain = parts.first, host == domain || host.hasSuffix("." + domain) else {
        return false
      }
      return parts.count == 1 || parsed.path.hasPrefix("/" + parts[1])
    }
  }

  /// Returns the URLs in `text` from `sources`.
  public static func known(in text: String, sources: [String]) -> [String] {
    return urls(in: text).filter { isKnown($0, sources: sources) }
  }
}
