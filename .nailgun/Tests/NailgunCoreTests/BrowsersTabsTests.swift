import Testing

@testable import NailgunCore

@Suite struct BrowsersTabsTests {
  @Test func braveMatchersSplitChromeAndMeetTabs() {
    let matchers = BrowserTabs.braveMatchers(
      chromeTitles: ["Remediation page"], chromeURLPrefixes: ["https://a/"],
      meetURLPrefixes: ["https://meet.google.com/"])
    let tabs = [
      BrowserTab(window: 1, index: 1, title: "Remediation page", url: "https://x"),
      BrowserTab(window: 1, index: 2, title: "Standup", url: "https://meet.google.com/abc"),
      BrowserTab(window: 1, index: 3, title: "Other", url: "https://example.com"),
    ]
    let (matched, close) = BrowserTabs.matching(tabs, matchers: matchers)
    #expect(matched == ["chrome": ["https://x"], "meet": ["https://meet.google.com/abc"]])
    #expect(close.map(\.index) == [2, 1])
  }

  @Test func braveMatchersMoveAMeetingAfterItsSignInRedirect() {
    let matchers = BrowserTabs.braveMatchers(
      chromeTitles: [], chromeURLPrefixes: [], meetURLPrefixes: ["https://meet.google.com/"])
    let url = "https://meet.google.com/pmt-igrj-mwd?authuser=0&pli=1"
    let (matched, _) = BrowserTabs.matching(
      [BrowserTab(window: 2, index: 4, title: "Meet - pmt-igrj-mwd", url: url)], matchers: matchers)
    #expect(matched["meet"] == [url])
  }

  @Test func tabLinksAcceptsMatchingURLsOncePerVisit() {
    var links = TabLinks(prefixes: ["https://github.com/"])
    let seen = ["https://github.com/a", "https://github.com/a", "https://x.com", "https://github.com/a"].map {
      links.accept($0)
    }
    #expect(seen == [true, false, false, true])
  }

  @Test func stayingHostsAreTheConfiguredAndKeptOnes() {
    #expect(
      BrowserTabs.stayingHosts(configured: ["google.com"], kept: ["b.com", "a.com"]) == [
        "google.com", "a.com", "b.com",
      ])
  }

  @Test func keptHostsStayWhenMovingTabs() {
    let tabs = [
      BrowserTab(window: 1, index: 1, title: "A", url: "https://a.com/x"),
      BrowserTab(window: 1, index: 2, title: "B", url: "https://b.com/x"),
    ]
    let hosts = BrowserTabs.stayingHosts(configured: [], kept: ["a.com"])
    #expect(BrowserTabs.moving(tabs, stayingHosts: hosts).urls == ["https://b.com/x"])
  }
}

@Suite struct BrowsersNetworkWaitTests {
  private let wait = NetworkWait(timeout: 300, pollInterval: 5)

  @Test func doneWhenTheNetworkIsReachable() {
    #expect(wait.isDone(reachable: true, elapsed: 0))
  }

  @Test func waitsWhileUnreachableBeforeTheTimeout() {
    #expect(!wait.isDone(reachable: false, elapsed: 300))
  }

  @Test func doneAfterTheTimeoutEvenUnreachable() {
    #expect(wait.isDone(reachable: false, elapsed: 301))
  }
}
