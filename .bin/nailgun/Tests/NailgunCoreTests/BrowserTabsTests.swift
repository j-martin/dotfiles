import Foundation
import Testing

@testable import NailgunCore

@Suite struct BrowserTabsTests {
  private let tabs = [
    BrowserTab(window: 1, index: 1, title: "Inbox - Gmail", url: "https://mail.google.com/mail/u/0"),
    BrowserTab(window: 1, index: 2, title: "Meet - Standup", url: "https://meet.google.com/abc"),
    BrowserTab(window: 2, index: 1, title: "Docs", url: "https://docs.google.com/x"),
    BrowserTab(window: 2, index: 2, title: "Settings", url: "chrome://settings"),
  ]

  @Test func matchingReturnsTheUrlsByMatcherAndClosesTheLastTabsFirst() {
    let (matched, close) = BrowserTabs.matching(
      tabs,
      matchers: [
        "meet": TabMatcher(titles: ["Meet - "]),
        "google": TabMatcher(urlPrefixes: ["https://mail.google.com", "https://docs.google.com"]),
      ])
    #expect(
      matched == [
        "meet": ["https://meet.google.com/abc"],
        "google": ["https://mail.google.com/mail/u/0", "https://docs.google.com/x"],
      ])
    #expect(close.map { [$0.window, $0.index] } == [[1, 2], [1, 1], [2, 1]])
  }

  @Test func matchingGivesATabToTheFirstMatcherByName() {
    let (matched, _) = BrowserTabs.matching(
      tabs, matchers: ["b": TabMatcher(titles: ["Docs"]), "a": TabMatcher(titles: ["Docs"])])
    #expect(matched == ["a": ["https://docs.google.com/x"], "b": []])
  }

  @Test func movingKeepsOtherSchemesAndTheStayingHostsWithTheirSubdomains() {
    let (urls, close) = BrowserTabs.moving(tabs, stayingHosts: ["google.com"])
    #expect(urls.isEmpty && close.isEmpty)
    let (moved, _) = BrowserTabs.moving(tabs, stayingHosts: ["meet.google.com"])
    #expect(moved == ["https://mail.google.com/mail/u/0", "https://docs.google.com/x"])
  }

  @Test func hostIsLowercasedWithoutPort() {
    #expect(BrowserTabs.host("HTTPS://Example.COM:8080/a") == "example.com")
    #expect(BrowserTabs.host("file:///tmp") == nil)
  }

  @Test func tabMatcherDecodesAnEmptyObject() throws {
    let matcher = try JSONDecoder().decode(TabMatcher.self, from: Data(#"{"titles":{}}"#.utf8))
    #expect(matcher == TabMatcher())
  }
}
