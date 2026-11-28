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

  @Test func clicksNotificationsLowerOnANotchScreen() {
    let flat = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let notch = CGRect(x: 0, y: 0, width: 1728, height: 1125)
    #expect(NotificationClick.point(in: flat, offsetX: 120, offsetY: 70) == CGPoint(x: 1608, y: 70))
    #expect(NotificationClick.point(in: notch, offsetX: 120, offsetY: 70) == CGPoint(x: 1608, y: 110))
  }

  @Test func buildsTheITermDetails() {
    var session = ITermSession(name: "zsh", autoName: "", hostname: "mac", username: "jm", jobName: "vim")
    session.name = "zsh"
    #expect(session.title == "zsh")
    #expect(session.details == ["jm@mac", "$ vim"])
    session.commandLine = "make"
    #expect(session.details == ["jm@mac", "$ make"])
    session.commandLine = String(repeating: "a", count: 250)
    #expect(session.details[1] == "$ " + String(repeating: "a", count: 200) + "…")
    #expect(ITermSession().workingDirectory == nil)
  }

  @Test func buildsAnActivityEventLine() throws {
    let line = try #require(
      LogEvent.line(logger: "activity", type: "unlock", timestamp: "2026-11-28T10:00:00-05:00"))
    let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String])
    #expect(
      object == ["level": "info", "logger": "activity", "type": "unlock", "timestamp": "2026-11-28T10:00:00-05:00"])
  }
}
