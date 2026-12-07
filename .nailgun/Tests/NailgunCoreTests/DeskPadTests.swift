import CoreGraphics
import Foundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct DeskPadSettingsTests {
  @Test func turnsEverythingOnByDefault() throws {
    let settings = try YAMLDecoder().decode(DeskPadSettings.self, from: "{}")
    #expect(settings == DeskPadSettings())
  }

  @Test func readsASwitchTurnedOff() throws {
    let settings = try YAMLDecoder().decode(DeskPadSettings.self, from: "confineCursor: false")
    #expect(!settings.confineCursor)
  }

  @Test func readsTheAlertOnExitSwitch() throws {
    let settings = try YAMLDecoder().decode(DeskPadSettings.self, from: "alertOnExit: false")
    #expect(!settings.alertOnExit)
  }

  @Test func readsTheRaiseOnAppSwitchSwitch() throws {
    let settings = try YAMLDecoder().decode(DeskPadSettings.self, from: "raiseOnAppSwitch: false")
    #expect(!settings.raiseOnAppSwitch)
    #expect(DeskPadSettings().raiseOnAppSwitch)
  }

  @Test func readsTheCycleOrder() throws {
    let settings = try YAMLDecoder().decode(DeskPadSettings.self, from: "cycle: [zoom, deskpad]")
    #expect(settings.cycle == [.zoom, .deskpad])
  }
}

@Suite struct MeetingAppTests {
  @Test func findsAZoomMeeting() {
    #expect(MeetingApp.ofWindow(bundleID: "us.zoom.xos", title: "Zoom Meeting") == .zoom)
  }

  @Test func ignoresTheZoomHomeWindow() {
    #expect(MeetingApp.ofWindow(bundleID: "us.zoom.xos", title: "Zoom Workplace") == nil)
  }

  @Test func findsASlackHuddle() {
    #expect(MeetingApp.ofWindow(bundleID: "com.tinyspeck.slackmacgap", title: "Huddle: #team") == .slackHuddle)
  }

  @Test func ignoresASlackChannel() {
    #expect(MeetingApp.ofWindow(bundleID: "com.tinyspeck.slackmacgap", title: "Activity - Slack") == nil)
  }

  @Test func findsATeamsMeeting() {
    #expect(
      MeetingApp.ofWindow(bundleID: "com.microsoft.teams2", title: "Meeting with Ana | Microsoft Teams") == .teams)
  }

  @Test func ignoresTheTeamsCalendar() {
    #expect(MeetingApp.ofWindow(bundleID: "com.microsoft.teams2", title: "Calendar | Microsoft Teams") == nil)
  }

  @Test func findsAMeetCall() {
    #expect(MeetingApp.isMeetCall("https://meet.google.com/abc-defg-hij?authuser=0"))
  }

  @Test func ignoresTheMeetHomePage() {
    #expect(!MeetingApp.isMeetCall("https://meet.google.com/landing"))
  }
}

@Suite struct MeetingCycleTests {
  @Test func startsWithTheFirstOpenApp() {
    #expect(MeetingCycle.next(cycle: MeetingApp.allCases, open: [.zoom, .deskpad], current: nil) == .deskpad)
  }

  @Test func goesToTheNextOpenApp() {
    #expect(MeetingCycle.next(cycle: MeetingApp.allCases, open: [.zoom, .deskpad], current: .deskpad) == .zoom)
  }

  @Test func wrapsAround() {
    #expect(MeetingCycle.next(cycle: MeetingApp.allCases, open: [.zoom, .deskpad], current: .zoom) == .deskpad)
  }

  @Test func skipsAnAppLeftOutOfTheCycle() {
    #expect(MeetingCycle.next(cycle: [.zoom], open: [.zoom, .deskpad], current: nil) == .zoom)
  }

  @Test func returnsNothingWhenNoneIsOpen() {
    #expect(MeetingCycle.next(cycle: MeetingApp.allCases, open: [], current: nil) == nil)
  }
}

@Suite struct DeskPadGeometryTests {
  // The DeskPad window seen live: a 1440×900 display left of the main screen, its window under a 28 pt title bar.
  let geometry = DeskPadGeometry(
    window: CGRect(x: 129, y: 148, width: 1440, height: 928), display: CGRect(x: -1440, y: 0, width: 1440, height: 900))
  let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)

  @Test func showsTheDisplayUnderTheTitleBar() {
    #expect(geometry.content == CGRect(x: 129, y: 176, width: 1440, height: 900))
  }

  @Test func mapsAPointOfTheWindowToTheDisplay() {
    #expect(geometry.toDisplay(CGPoint(x: 229, y: 276)) == CGPoint(x: -1340, y: 100))
  }

  @Test func mapsNothingOnTheTitleBar() {
    #expect(geometry.toDisplay(CGPoint(x: 229, y: 160)) == nil)
  }

  @Test func mapsAHalfSizeWindow() {
    let small = DeskPadGeometry(
      window: CGRect(x: 0, y: 0, width: 720, height: 478), display: CGRect(x: -1440, y: 0, width: 1440, height: 900))
    #expect(small.toDisplay(CGPoint(x: 360, y: 253)) == CGPoint(x: -720, y: 450))
  }

  @Test func letsThePointerMoveWithinTheDisplay() {
    let exit = geometry.exit(
      from: CGPoint(x: -700, y: 400), to: CGPoint(x: -690, y: 400), delta: CGVector(dx: 10, dy: 0), screen: screen)
    #expect(exit == nil)
  }

  @Test func movesThePointerCrossingToTheMainScreenRightOfTheWindow() {
    let exit = geometry.exit(
      from: CGPoint(x: -2, y: 400), to: CGPoint(x: 3, y: 400), delta: CGVector(dx: 5, dy: 0), screen: screen)
    #expect(exit == CGPoint(x: 1577, y: 576))
  }

  @Test func movesThePointerPushingAgainstTheLeftEdgeLeftOfTheWindow() {
    let exit = geometry.exit(
      from: CGPoint(x: -1440, y: 100), to: CGPoint(x: -1440, y: 100), delta: CGVector(dx: -4, dy: 0), screen: screen)
    #expect(exit == CGPoint(x: 121, y: 276))
  }

  @Test func movesThePointerPushingAgainstTheTopEdgeAboveTheTitleBar() {
    let exit = geometry.exit(
      from: CGPoint(x: -1340, y: 0), to: CGPoint(x: -1340, y: 0), delta: CGVector(dx: 0, dy: -3), screen: screen)
    #expect(exit == CGPoint(x: 229, y: 140))
  }

  @Test func keepsThePointerOnTheScreenOfTheWindow() {
    let wide = DeskPadGeometry(
      window: CGRect(x: 0, y: 39, width: 1440, height: 928), display: CGRect(x: -1440, y: 0, width: 1440, height: 900))
    let exit = wide.exit(
      from: CGPoint(x: -1440, y: 100), to: CGPoint(x: -1440, y: 100), delta: CGVector(dx: -4, dy: 0), screen: screen)
    #expect(exit?.x == 0)
  }

  @Test func ignoresAPointerThatWasNotOnTheDisplay() {
    let exit = geometry.exit(
      from: CGPoint(x: 10, y: 400), to: CGPoint(x: 3, y: 400), delta: CGVector(dx: -7, dy: 0), screen: screen)
    #expect(exit == nil)
  }
}
