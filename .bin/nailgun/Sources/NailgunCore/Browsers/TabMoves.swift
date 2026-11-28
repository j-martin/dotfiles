import Foundation

extension BrowserTabs {
  /// Returns the matchers of the Brave tabs to move: `chrome` to Google Chrome and `meet` to the Google Meet app.
  public static func braveMatchers(
    chromeTitles: [String], chromeURLPrefixes: [String], meetURLPrefixes: [String]
  ) -> [String: TabMatcher] {
    return [
      "chrome": TabMatcher(titles: chromeTitles, urlPrefixes: chromeURLPrefixes),
      "meet": TabMatcher(urlPrefixes: meetURLPrefixes),
    ]
  }

  /// Returns the hosts staying in Google Chrome: the `configured` ones and the `kept` ones opened there on purpose.
  public static func stayingHosts(configured: [String], kept: Set<String>) -> [String] {
    return configured + kept.sorted()
  }
}
