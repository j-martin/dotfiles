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

  @Test func forgetsTerminatedApps() {
    var recency = AppRecency([1, 2])
    recency.terminated(1)
    #expect(recency == AppRecency([2]))
  }

  @Test func turnsEverythingOnByDefault() throws {
    #expect(try YAMLDecoder().decode(WindowSwitcherSettings.self, from: "{}") == WindowSwitcherSettings())
  }

  @Test func readsTheThumbnailsSwitch() throws {
    let settings = try YAMLDecoder().decode(WindowSwitcherSettings.self, from: "thumbnails: false")
    #expect(!settings.thumbnails)
  }
}
