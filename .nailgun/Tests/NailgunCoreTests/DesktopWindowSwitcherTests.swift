import Foundation
import NailgunFoundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct DesktopWindowSwitcherTests {
  private let apps = [
    SwitcherApp(
      pid: 1, name: "Herdr", windows: [SwitcherWindow(id: 10, title: "agents"), SwitcherWindow(id: 11, title: "logs")]),
    SwitcherApp(
      pid: 2, name: "Brave",
      windows: [SwitcherWindow(id: 20, title: "Pull requests"), SwitcherWindow(id: 21, title: "Jira board")]),
    SwitcherApp(pid: 3, name: "Emacs", windows: [SwitcherWindow(id: 30, title: "configuration.org")]),
  ]

  @Test func opensOnThePreviousApp() {
    #expect(WindowSwitcherState(apps: apps).selectedApp?.pid == 2)
  }

  @Test func opensOnTheLastAppInReverse() {
    #expect(WindowSwitcherState(apps: apps, reverse: true).selectedApp?.pid == 3)
  }

  @Test func opensOnTheOnlyApp() {
    #expect(WindowSwitcherState(apps: [apps[0]]).selectedApp?.pid == 1)
  }

  @Test func wrapsAroundTheApps() {
    var state = WindowSwitcherState(apps: apps)
    state.nextApp()
    state.nextApp()
    #expect(state.selectedApp?.pid == 1)
    state.previousApp()
    #expect(state.selectedApp?.pid == 3)
  }

  @Test func aQuitAppLeavesTheSelectionOnTheNextOne() {
    var state = WindowSwitcherState(apps: apps)
    state.remove(pid: 2)
    #expect(state.selectedApp?.pid == 3)
  }

  @Test func quittingTheLastAppSelectsTheOneBefore() {
    var state = WindowSwitcherState(apps: apps, reverse: true)
    state.remove(pid: 3)
    #expect(state.selectedApp?.pid == 2)
  }

  @Test func quittingTheOnlyAppLeavesNoSelection() {
    var state = WindowSwitcherState(apps: [apps[0]])
    state.remove(pid: 1)
    #expect(state.selectedApp == nil)
  }

  @Test func jumpsToAnAppByItsNumber() {
    var state = WindowSwitcherState(apps: apps)
    state.nextWindow()
    state.selectApp(at: 2)
    #expect(state.target == .app(pid: 3))
  }

  @Test func ignoresAJumpPastTheLastApp() {
    var state = WindowSwitcherState(apps: apps)
    state.selectApp(at: 8)
    #expect(state.selectedApp?.pid == 2)
  }

  @Test func goesToTheAppWithoutMovingInTheColumn() {
    #expect(WindowSwitcherState(apps: apps).target == .app(pid: 2))
  }

  @Test func goesDownTheColumnToTheWindows() {
    var state = WindowSwitcherState(apps: apps)
    state.nextWindow()
    #expect(state.target == .window(pid: 2, id: 20))
    state.nextWindow()
    state.nextWindow()
    #expect(state.target == .window(pid: 2, id: 21))
  }

  @Test func selectsAClickedWindow() {
    var state = WindowSwitcherState(apps: apps)
    state.selectWindow(at: 1)
    #expect(state.target == .window(pid: 2, id: 21))
  }

  @Test func ignoresAClickPastTheLastWindow() {
    var state = WindowSwitcherState(apps: apps)
    state.selectWindow(at: 5)
    #expect(state.target == .app(pid: 2))
  }

  @Test func goesBackUpTheColumnToTheApp() {
    var state = WindowSwitcherState(apps: apps)
    state.nextWindow()
    state.previousWindow()
    #expect(state.target == .app(pid: 2))
  }

  @Test func changingAppsLeavesTheColumn() {
    var state = WindowSwitcherState(apps: apps)
    state.nextWindow()
    state.nextApp()
    #expect(state.target == .app(pid: 3))
  }

  @Test func typingKeepsTheAppsMatchingByName() {
    var state = WindowSwitcherState(apps: apps)
    state.type("emac")
    #expect(state.visibleApps.map(\.pid) == [3])
    #expect(state.target == .app(pid: 3))
  }

  @Test func typingKeepsTheMatchingWindowsOfTheOtherApps() {
    var state = WindowSwitcherState(apps: apps)
    state.type("jira")
    #expect(state.visibleApps == [SwitcherApp(pid: 2, name: "Brave", windows: [apps[1].windows[1]])])
    #expect(state.target == .window(pid: 2, id: 21))
  }

  @Test func selectsTheBestMatchingAppOverTheMostRecentOne() {
    let apps = [
      SwitcherApp(pid: 1, name: "Herdr"), SwitcherApp(pid: 2, name: "Gather Rain App"),
      SwitcherApp(pid: 3, name: "Granola"),
    ]
    var state = WindowSwitcherState(apps: apps)
    state.type("gra")
    #expect(state.selectedApp?.pid == 3)
  }

  @Test func ranksTheAppsMatchingByNameBeforeTheOnesMatchingByWindows() {
    let apps = [
      SwitcherApp(pid: 1, name: "Brave", windows: [SwitcherWindow(id: 10, title: "Granola notes")]),
      SwitcherApp(pid: 2, name: "Granola"),
    ]
    var state = WindowSwitcherState(apps: apps)
    state.type("granola")
    #expect(state.visibleApps.map(\.pid) == [2, 1])
  }

  @Test func ranksTheMatchingWindowsOfAnApp() {
    let apps = [
      SwitcherApp(
        pid: 1, name: "Brave",
        windows: [SwitcherWindow(id: 10, title: "just in random apps"), SwitcherWindow(id: 11, title: "Jira board")]),
      SwitcherApp(pid: 2, name: "Emacs"),
    ]
    var state = WindowSwitcherState(apps: apps)
    state.type("jira")
    #expect(state.target == .window(pid: 1, id: 11))
  }

  @Test func deletingWidensTheMatchesAgain() {
    var state = WindowSwitcherState(apps: apps)
    state.type("jx")
    #expect(state.selectedApp == nil)
    state.deleteBackward()
    #expect(state.query == "j")
    #expect(state.target != nil)
  }

  @Test func windowsReadLaterKeepTheSelection() {
    var state = WindowSwitcherState(apps: apps.map { SwitcherApp(pid: $0.pid, name: $0.name) })
    state.setWindows(apps[1].windows, of: 2)
    state.nextWindow()
    #expect(state.target == .window(pid: 2, id: 20))
  }

  @Test func hangsTheWindowsBelowTheRowOnTheApp() {
    let column = SwitcherColumn(count: 3, selected: nil, aboveLimit: 2, belowLimit: 5)
    #expect(column == SwitcherColumn(above: [], below: [0, 1, 2]))
  }

  @Test func raisesThePassedWindowsAboveTheRow() {
    let column = SwitcherColumn(count: 5, selected: 3, aboveLimit: 2, belowLimit: 5)
    #expect(column == SwitcherColumn(above: [2, 1], below: [3, 4]))
  }

  @Test func ordersTheAppsByLastActivation() {
    var recency = AppRecency()
    recency.activated(2)
    recency.activated(3)
    recency.activated(2)
    #expect(recency.sorted([1, 2, 3, 4]) == [2, 3, 1, 4])
  }

  @Test func pausesTheActivationsWhileOpen() {
    var pause = SwitcherPause()
    pause.pause()
    #expect(pause.isPaused())
  }

  @Test func leavesOutTheLateActivationsAfterResuming() {
    let now = Date(timeIntervalSince1970: 1000)
    var pause = SwitcherPause()
    pause.pause()
    pause.resume(at: now, quiet: 1)
    #expect(
      [pause.isPaused(at: now.addingTimeInterval(0.5)), pause.isPaused(at: now.addingTimeInterval(2))] == [true, false])
  }

  @Test func ordersTheWindowsByLastSwitchThenFrontToBack() {
    let now = Date(timeIntervalSince1970: 1000)
    let windows = [
      SwitcherWindow(id: 1, title: "front, never"),
      SwitcherWindow(id: 2, title: "old", lastFocused: now),
      SwitcherWindow(id: 3, title: "back, never"),
      SwitcherWindow(id: 4, title: "latest", lastFocused: now.addingTimeInterval(60)),
    ]
    #expect(SwitcherWindow.ordered(windows).map(\.id) == [4, 2, 1, 3])
  }

  @Test func keepsTheWindowsOrderedOnceRead() {
    let now = Date(timeIntervalSince1970: 1000)
    var state = WindowSwitcherState(apps: [SwitcherApp(pid: 1, name: "Brave")], reverse: false)
    state.setWindows(
      [SwitcherWindow(id: 1, title: "raised by a preview"), SwitcherWindow(id: 2, title: "used", lastFocused: now)],
      of: 1)
    #expect(state.apps[0].windows.map(\.id) == [2, 1])
  }

  @Test func centersTheRowOnTheSelectionWhenOpening() {
    #expect(SwitcherRow.first(previous: nil, selected: 10, count: 20, fitting: 6) == 7)
  }

  @Test func keepsTheRowStillWhileTheSelectionShows() {
    #expect(SwitcherRow.first(previous: 7, selected: 12, count: 20, fitting: 6) == 7)
  }

  @Test func scrollsTheRowJustEnoughToShowTheSelection() {
    let right = SwitcherRow.first(previous: 7, selected: 13, count: 20, fitting: 6)
    let left = SwitcherRow.first(previous: 7, selected: 5, count: 20, fitting: 6)
    let all = SwitcherRow.first(previous: 18, selected: 2, count: 4, fitting: 6)
    #expect(right == 8)
    #expect(left == 5)
    #expect(all == 0)
  }

  @Test func onlyTheLatestTicketIsLatest() {
    let latest = LatestOnly()
    let first = latest.next()
    let second = latest.next()
    #expect([latest.isLatest(first), latest.isLatest(second)] == [false, true])
  }

  @Test func countsTheActivationsByDefault() {
    #expect(!SwitcherPause().isPaused())
  }

  @Test func remembersWhenAWindowWasLastFocused() {
    let now = Date(timeIntervalSince1970: 1000)
    var recency = WindowRecency()
    recency.focused(10, at: now)
    #expect(recency.lastFocused(10) == now)
  }

  @Test func forgetsTheClosedWindows() {
    var recency = WindowRecency()
    recency.focused(10)
    recency.keep([11])
    #expect(recency.lastFocused(10) == nil)
  }

  @Test func saysHowLongAgo() {
    let now = Date(timeIntervalSince1970: 100_000)
    let ago = { (seconds: TimeInterval) in RelativeTime.ago(now.addingTimeInterval(-seconds), now: now) }
    #expect([ago(10), ago(300), ago(7200), ago(180_000)] == ["just now", "5 min ago", "2 h ago", "2 d ago"])
  }

  @Test func describesAWindow() {
    let now = Date(timeIntervalSince1970: 1000)
    let window = SwitcherWindow(id: 1, title: "a", isMinimized: true, lastFocused: now.addingTimeInterval(-120))
    #expect(window.detail(now: now) == "switched to 2 min ago · minimized")
  }

  @Test func describesAWindowNotSwitchedTo() {
    #expect(SwitcherWindow(id: 1, title: "a").detail() == "not switched to yet")
  }

  @Test func forgetsTerminatedApps() {
    var recency = AppRecency([1, 2])
    recency.terminated(1)
    #expect(recency == AppRecency([2]))
  }

  @Test func turnsEverythingOnByDefault() throws {
    #expect(try YAMLDecoder().decode(WindowSwitcherSettings.self, from: "{}") == WindowSwitcherSettings())
  }
}
