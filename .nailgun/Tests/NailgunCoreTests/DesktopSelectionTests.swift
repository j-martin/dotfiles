import CoreGraphics
import Foundation
import Testing

@testable import NailgunCore

@Suite struct DesktopSelectionTests {
  @Test func opensURLs() {
    #expect(SelectionActions.classify("see https://e.com") == .openURL("see https://e.com"))
  }

  @Test func recognizesEpochs() {
    #expect(SelectionActions.classify("1700000000") == .epoch(1_700_000_000))
    #expect(SelectionActions.classify(" 1700000000000\n") == .epoch(1_700_000_000_000))
  }

  @Test func searchesEverythingElse() {
    #expect(SelectionActions.classify("hello world") == .search("hello world"))
    #expect(SelectionActions.classify("123") == .search("123"))
    #expect(SelectionActions.classify("note 1700000000") == .search("note 1700000000"))
  }

  @Test func encodesTheSearchURL() {
    #expect(SelectionActions.searchURL("https://g/?q=", text: "a b&c") == "https://g/?q=a%20b%26c")
  }

  @Test func describesHowLongAgoInSecondsOrMilliseconds() {
    let day: Double = 24 * 60 * 60
    let expected = "2880 mins / 48 hours / 2 days / 0 months ago"
    #expect(SelectionActions.ageDescription(epoch: 1_700_000_000, now: 1_700_000_000 + 2 * day) == expected)
    #expect(SelectionActions.ageDescription(epoch: 1_700_000_000_000, now: 1_700_000_000 + 2 * day) == expected)
  }

  @Test func splitsLinesSkippingEmptyOnes() {
    #expect(SelectionActions.lines(of: "a\r\n\nb\rc\n") == ["a", "b", "c"])
  }

  @Test func picksTheFirstNotificationAloneBeforeAStack() {
    let subroles = [nil, "AXHostingView", "AXNotificationCenterBannerStack", "AXNotificationCenterBanner"]
    #expect(NotificationClick.latest(subroles) == 3)
    #expect(NotificationClick.latest([nil, "AXNotificationCenterAlertStack"]) == 1)
    #expect(NotificationClick.latest([nil, "AXHostingView"]) == nil)
  }

  @Test func opensWithPressAndClosesWithTheCloseAction() {
    let actions = [
      "AXPress", "Name:Show Details\nTarget:0x0\nSelector:(null)", "Name:Close\nTarget:0x0\nSelector:(null)",
    ]
    #expect(NotificationClick.action(.open, in: actions) == "AXPress")
    #expect(NotificationClick.action(.close, in: actions) == "Name:Close\nTarget:0x0\nSelector:(null)")
    #expect(NotificationClick.action(.close, in: ["AXPress", "Name:Clear All"]) == "Name:Clear All")
    #expect(NotificationClick.action(.close, in: ["AXPress"]) == nil)
  }

  @Test func buildsAnActivityEventLine() throws {
    let line = try #require(
      LogEvent.line(logger: "activity", type: "unlock", timestamp: "2026-11-28T10:00:00-05:00"))
    let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String])
    #expect(
      object == ["level": "info", "logger": "activity", "type": "unlock", "timestamp": "2026-11-28T10:00:00-05:00"])
  }
}
