import Testing

@testable import NailgunCore

@Suite struct BrowsersLinksTests {
  @Test func isMeetURLAcceptsAMeetingURL() {
    #expect(GoogleMeetLinks.isMeetURL("https://meet.google.com/meet/tnx-nyob-sck?authuser=0&pli=1"))
  }

  @Test func isMeetURLIgnoresTheHostCase() {
    #expect(GoogleMeetLinks.isMeetURL("https://Meet.Google.com/tnx-nyob-sck"))
  }

  @Test func isMeetURLRejectsOtherGoogleHosts() {
    #expect(!GoogleMeetLinks.isMeetURL("https://drive.google.com/drive/u/0/my-drive"))
  }

  @Test func isMeetURLRejectsAMeetURLInThePathOfAnotherHost() {
    #expect(!GoogleMeetLinks.isMeetURL("https://example.com/?next=https://meet.google.com/abc"))
  }

  @Test func isMeetURLRejectsNonHttpURLs() {
    #expect(!GoogleMeetLinks.isMeetURL("chrome://newtab/"))
  }

  @Test func launchArgumentsAskChromeToLaunchTheAppAtTheURL() {
    #expect(
      GoogleMeetLinks.launchArguments(appID: "abc", url: "https://meet.google.com/x") == [
        "--app-id=abc", "--app-launch-url-for-shortcuts-menu-item=https://meet.google.com/x",
      ])
  }

  @Test func zoomDeepLinkKeepsTheMeetingIDAndParams() {
    #expect(
      ZoomLinks.deepLink(url: "https://acme.zoom.us/j/123456789?pwd=abc", encodedParams: "pwd=abc")
        == "zoommtg://zoom.us/join?confno=123456789&pwd=abc")
  }

  @Test func zoomDeepLinkWithoutAMeetingIDHasAnEmptyConfno() {
    #expect(
      ZoomLinks.deepLink(url: "https://acme.zoom.us/my/x", encodedParams: "") == "zoommtg://zoom.us/join?confno=&")
  }

  @Test func zoomHostsAreZoomAndItsSubdomains() {
    #expect(ZoomLinks.isZoomHost("acme.ZOOM.us"))
    #expect(ZoomLinks.isZoomHost("zoom.us"))
    #expect(!ZoomLinks.isZoomHost("notzoom.us"))
    #expect(!ZoomLinks.isZoomHost("zoom.us.example.com"))
  }

  @Test func encodedParamsIsWhatFollowsTheLastQuestionMark() {
    #expect(LinkRouting.encodedParams("https://a.zoom.us/j/1?pwd=x&y=z") == "pwd=x&y=z")
    #expect(LinkRouting.encodedParams("https://a.zoom.us/j/1") == "")
  }

  @Test func fileURLReplacesThePrefixHandedOverByMacOS() {
    #expect(LinkRouting.fileURL("http:a//tmp/x.html") == "file:///tmp/x.html")
    #expect(LinkRouting.fileURL("http://example.com") == "http://example.com")
  }

  @Test func slackMessageURLsAreRecognized() {
    #expect(LinkRouting.isSlackMessageURL("https://acme.slack.com/archives/C1/p123"))
    #expect(!LinkRouting.isSlackMessageURL("https://acme.slack.com/team/U1"))
  }

  @Test func launchHandsTheArgumentsToTheRunningChrome() {
    #expect(
      GoogleMeetLinks.launch(url: "https://meet.google.com/x", chromeRunning: true)
        == .handOff(GoogleMeetLinks.launchArguments(url: "https://meet.google.com/x")))
  }

  @Test func launchStartsChromeWhenItIsNotRunning() {
    #expect(
      GoogleMeetLinks.launch(url: "https://meet.google.com/x", chromeRunning: false)
        == .launchChrome(GoogleMeetLinks.launchArguments(url: "https://meet.google.com/x")))
  }

  @Test func appleScriptTimeoutWrapsTheSource() {
    #expect(
      AppleScriptSource.withTimeout("count windows", seconds: 5)
        == "with timeout of 5 seconds\ncount windows\nend timeout")
  }

  @Test func appleScriptWithoutTimeoutKeepsTheSource() {
    #expect(AppleScriptSource.withTimeout("count windows", seconds: nil) == "count windows")
  }
}

@Suite struct BrowsersRoutingTests {
  private func route(
    _ routing: inout LinkRouting, _ url: String, slack: @escaping (String, String) -> String? = { _, _ in nil }
  ) -> LinkRoute {
    return routing.route(url, host: BrowserTabs.host(url), slackDeepLink: slack)
  }

  @Test func meetURLsOpenInTheMeetApp() {
    var routing = LinkRouting()
    #expect(route(&routing, "https://meet.google.com/abc") == .meet("https://meet.google.com/abc"))
  }

  @Test func zoomURLsOpenAsDeepLinksInZoom() {
    var routing = LinkRouting()
    #expect(
      route(&routing, "https://acme.zoom.us/j/42?pwd=p")
        == .open(bundleID: "us.zoom.xos", url: "zoommtg://zoom.us/join?confno=42&pwd=p"))
  }

  @Test func slackMessageURLsOpenWithTheDeepLinkOfTheSlackStep() {
    var routing = LinkRouting()
    let url = "https://acme.slack.com/archives/C1/p1?thread_ts=2"
    #expect(
      route(&routing, url, slack: { _, params in "slack://x?" + params })
        == .open(bundleID: LinkRouting.slackBundleID, url: "slack://x?thread_ts=2"))
  }

  @Test func slackMessageURLsWithoutADeepLinkOpenInBrave() {
    var routing = LinkRouting()
    let url = "https://acme.slack.com/archives/C1/p1"
    #expect(route(&routing, url) == .open(bundleID: LinkRouting.defaultBundleID, url: url))
  }

  @Test func otherURLsOpenInBrave() {
    var routing = LinkRouting()
    #expect(
      route(&routing, "https://example.com/")
        == .open(bundleID: LinkRouting.defaultBundleID, url: "https://example.com/")
    )
  }

  @Test func theSameURLTwiceFallsBackToBrave() {
    var routing = LinkRouting()
    let url = "https://meet.google.com/abc"
    _ = route(&routing, url)
    #expect(route(&routing, url) == .open(bundleID: LinkRouting.defaultBundleID, url: url))
  }

  @Test func aDifferentURLBetweenRepeatsRoutesAgain() {
    var routing = LinkRouting()
    _ = route(&routing, "https://meet.google.com/abc")
    _ = route(&routing, "https://example.com/")
    #expect(route(&routing, "https://meet.google.com/abc") == .meet("https://meet.google.com/abc"))
  }

  @Test func urlsWithoutAHostAreFiles() {
    var routing = LinkRouting()
    #expect(
      routing.route("http:a//tmp/x.html", host: nil, slackDeepLink: { _, _ in nil }) == .file("file:///tmp/x.html"))
  }
}

@Suite struct BrowsersSignInButtonTests {
  @Test func matchesSignInAndLogInButtons() {
    #expect(SignInButton.matches(role: "AXButton", title: "Sign in", description: nil))
    #expect(SignInButton.matches(role: "AXButton", title: nil, description: "  LOG IN "))
    #expect(SignInButton.matches(role: "AXButton", title: "Signin", description: nil))
  }

  @Test func rejectsOtherLabelsAndRoles() {
    #expect(!SignInButton.matches(role: "AXButton", title: "Sign in with Google", description: nil))
    #expect(!SignInButton.matches(role: "AXLink", title: "Sign in", description: nil))
    #expect(!SignInButton.matches(role: "AXButton", title: nil, description: nil))
  }
}
