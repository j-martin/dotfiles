import CoreGraphics
import Foundation
import Testing

@testable import NailgunCore

@Suite struct HotkeyConfigTests {
  @Test func defaultsToHyperAndAddsShift() throws {
    let config = try HotkeyConfig.parse(
      """
      global:
        - key: J
          shift: true
          app: Slack
      """)
    #expect(config.global[0].chord == KeyChord(modifiers: [.cmd, .alt, .ctrl, .shift], key: "j"))
    #expect(config.global[0].action == .app(["Slack"]))
  }

  @Test func parsesActionsWithArgumentsAppsAndModes() throws {
    let config = try HotkeyConfig.parse(
      """
      apps:
        Messages:
          - {key: k, mods: [cmd], remap: {key: f, mods: [cmd]}}
      modes:
        - name: Hyper
          trigger: {key: space}
          bindings:
            - {key: i, action: audio.changeVolume, args: [-5], stay: true}
            - {key: r, action: reload}
      """)
    #expect(config.apps["Messages"]?[0].action == .remap(KeyChord(modifiers: [.cmd], key: "f")))
    let binding = try #require(config.modes.first?.bindings.first)
    #expect(binding.action == .named("audio.changeVolume", arguments: [.number(-5)]))
    #expect(!binding.exitsMode)
    #expect(config.modes.first?.bindings.last?.exitsMode == true)
  }

  @Test func listsTheBindingsOfAModeInItsOverlay() throws {
    let config = try HotkeyConfig.parse(
      """
      modes:
        - name: Hyper
          trigger: {key: space}
          overlayDelay: 0.5
          bindings:
            - {key: a, action: audio.pickOutputDevice, description: Pick output device}
            - {key: s, shift: true, action: secureInput}
      """)
    let mode = try #require(config.modes.first)
    #expect(mode.overlayDelay == 0.5)
    let lines = mode.overlay(hyper: config.hyper).split(separator: "\n").map(String.init)
    #expect(lines.first == "Hyper Mode")
    #expect(lines[1] == "A  Pick output device")
    #expect(lines[2].hasPrefix("⇧S  "))
    #expect(lines.last == "esc  Leave")
  }

  @Test func passesNoAppThroughByDefault() throws {
    let config = try HotkeyConfig.parse("global: []")
    #expect(!config.passesThrough("com.apple.ScreenSharing"))
  }

  @Test func readsThePassThroughAppsWithHyperEscapeReleasingThem() throws {
    let config = try HotkeyConfig.parse("passThrough: {apps: [com.apple.ScreenSharing]}")
    #expect(config.passesThrough("com.apple.ScreenSharing"))
    #expect(config.passThrough.release == KeyChord(modifiers: [.cmd, .alt, .ctrl], key: "escape"))
  }

  @Test func readsAnotherReleaseChordWithHyperByDefault() throws {
    let config = try HotkeyConfig.parse("passThrough: {apps: [a], release: {key: F19}}")
    #expect(config.passThrough.release == KeyChord(modifiers: [.cmd, .alt, .ctrl], key: "f19"))
  }

  @Test func rejectsAnUnknownReleaseKey() {
    #expect(throws: HotkeyConfig.Failure.self) {
      try HotkeyConfig.parse("passThrough: {apps: [a], release: {key: nope}}")
    }
  }

  @Test func countsAChordWithEveryHyperModifierAsHyper() {
    let config = HotkeyConfig()
    #expect(config.isHyper(KeyChord(modifiers: [.cmd, .alt, .ctrl, .shift], key: "j")))
  }

  @Test func doesNotCountACommandChordAsHyper() {
    let config = HotkeyConfig()
    #expect(!config.isHyper(KeyChord(modifiers: [.cmd], key: "space")))
  }

  @Test func rejectsABindingWithoutOrWithSeveralActions() {
    #expect(throws: HotkeyConfig.Failure.self) { try HotkeyConfig.parse("global: [{key: a}]") }
    #expect(throws: HotkeyConfig.Failure.self) { try HotkeyConfig.parse("global: [{key: a, app: X, action: y}]") }
  }

  @Test func rejectsAnUnknownKey() {
    #expect(throws: HotkeyConfig.Failure.self) { try HotkeyConfig.parse("global: [{key: nope, app: X}]") }
  }

  @Test func readsTheHotkeysOfTheConfigDirectory() throws {
    let path = Paths.expand(HotkeyConfig.defaultPath)
    try #require(FileManager.default.fileExists(atPath: path))
    let config = try HotkeyConfig.read(path: path)
    #expect(!config.global.isEmpty)
    let chords = config.global.map(\.chord)
    #expect(Set(chords).count == chords.count, "duplicate global hotkeys")
  }

  @Test func takesSeveralAppsTheFirstInstalledOneOpened() throws {
    let config = try HotkeyConfig.parse("global: [{key: c, app: [Reclaim, Google Calendar]}]")
    #expect(config.global[0].action == .app(["Reclaim", "Google Calendar"]))
    #expect(config.global[0].label == "Reclaim or Google Calendar")
    #expect(throws: HotkeyConfig.Failure.self) { try HotkeyConfig.parse("global: [{key: c, app: []}]") }
  }

  @Test func parsesCycleAppsAndRejectsAnEmptyList() throws {
    let config = try HotkeyConfig.parse("global: [{key: c, cycleApps: [Reclaim, Google Calendar]}]")
    #expect(config.global[0].action == .cycleApps(["Reclaim", "Google Calendar"]))
    #expect(config.global[0].label == "Reclaim / Google Calendar")
    #expect(throws: HotkeyConfig.Failure.self) { try HotkeyConfig.parse("global: [{key: c, cycleApps: []}]") }
  }

  @Test func labelsShowModifierSymbols() {
    #expect(KeyChord(modifiers: [.ctrl, .cmd], key: "space").label == "⌘⌃Space")
  }
}

@Suite struct AppCycleTests {
  let apps = ["Reclaim", "Google Calendar"]

  @Test func startsTheFirstInstalledAppWhenNoneIsRunning() {
    #expect(
      AppCycle.next(in: apps, frontmostNames: ["Herdr"], isRunning: { _ in false }, isInstalled: { apps.contains($0) })
        == "Reclaim")
  }

  @Test func focusesARunningAppFirstWhenComingFromAnotherApp() {
    #expect(
      AppCycle.next(
        in: apps, frontmostNames: ["Herdr"], isRunning: { $0 == "Google Calendar" },
        isInstalled: { apps.contains($0) }) == "Google Calendar")
  }

  @Test func cyclesToTheNextInstalledAppAndWrapsAround() {
    #expect(
      AppCycle.next(
        in: apps, frontmostNames: ["Reclaim"], isRunning: { $0 == "Reclaim" }, isInstalled: { apps.contains($0) })
        == "Google Calendar")
    #expect(
      AppCycle.next(
        in: apps, frontmostNames: ["Google Calendar"], isRunning: { apps.contains($0) },
        isInstalled: { apps.contains($0) }) == "Reclaim")
  }

  @Test func skipsAppsNeitherRunningNorInstalled() {
    #expect(
      AppCycle.next(
        in: apps, frontmostNames: ["Herdr"], isRunning: { _ in false }, isInstalled: { $0 == "Google Calendar" })
        == "Google Calendar")
    #expect(
      AppCycle.next(
        in: apps, frontmostNames: ["Google Calendar"], isRunning: { $0 == "Google Calendar" },
        isInstalled: { $0 == "Google Calendar" }) == "Google Calendar")
  }

  @Test func fallsBackToTheLastAppWhenNoneIsInstalled() {
    #expect(
      AppCycle.next(in: apps, frontmostNames: ["Herdr"], isRunning: { _ in false }, isInstalled: { _ in false })
        == "Google Calendar")
  }
}

@Suite struct WindowGeometryTests {
  private let screen = CGRect(x: 0, y: 25, width: 1000, height: 800)

  @Test func convertsUnitRectsBothWays() {
    let frame = WindowGeometry.frame(unit: [0.5, 0, 0.5, 1], in: screen)
    #expect(frame == CGRect(x: 500, y: 25, width: 500, height: 800))
    #expect(WindowGeometry.unit(of: frame, in: screen) == [0.5, 0, 0.5, 1])
  }

  @Test func cyclesPositionsStartingWithTheFirst() {
    let positions = [[0.0, 0, 0.5, 1], [0.0, 0, 0.7, 1]]
    let elsewhere = CGRect(x: 200, y: 185, width: 300, height: 240)
    let at = { (frame: CGRect) in WindowGeometry.index(of: frame, among: positions, in: self.screen, applied: nil) }
    #expect(at(elsewhere) == nil)
    #expect(WindowGeometry.nextIndex(after: nil, count: 2) == 0)
    #expect(WindowGeometry.nextIndex(after: at(WindowGeometry.frame(unit: positions[0], in: screen)), count: 2) == 1)
    #expect(WindowGeometry.nextIndex(after: at(WindowGeometry.frame(unit: positions[1], in: screen)), count: 2) == 0)
  }

  @Test func matchesAPositionTheAppSnappedTheWindowNear() {
    let positions = [[0.5, 0.0, 0.5, 1.0], [0.3, 0.0, 0.7, 1.0]]
    // A terminal snapping its size to its cells, a few pixels short of the right half.
    let snapped = CGRect(x: 503, y: 27, width: 494, height: 796)
    #expect(WindowGeometry.index(of: snapped, among: positions, in: screen, applied: nil) == 0)
  }

  @Test func remembersThePositionAppliedWhenTheAppTookAnotherFrame() {
    let positions = [[0.7, 0.0, 0.3, 1.0], [0.3, 0.0, 0.7, 1.0]]
    // An app with a minimum width, pushed back on the screen, as wide as the second position.
    let taken = CGRect(x: 300, y: 25, width: 700, height: 800)
    let applied = WindowGeometry.AppliedPosition(positions: positions, index: 0, frame: taken)
    #expect(WindowGeometry.index(of: taken, among: positions, in: screen, applied: applied) == 0)
    let other = WindowGeometry.AppliedPosition(positions: [[0.0, 0.0, 1.0, 1.0]], index: 0, frame: taken)
    #expect(WindowGeometry.index(of: taken, among: positions, in: screen, applied: other) == 1)
    let moved = taken.offsetBy(dx: -40, dy: 0)
    #expect(WindowGeometry.index(of: moved, among: positions, in: screen, applied: applied) == 1)
  }

  @Test func pushStaysOnTheScreen() {
    let frame = CGRect(x: 0, y: 25, width: 500, height: 400)
    #expect(WindowGeometry.push(frame, in: screen, dx: -1, dy: 0) == frame)
    #expect(WindowGeometry.push(frame, in: screen, dx: 1, dy: 1) == CGRect(x: 100, y: 225, width: 500, height: 400))
  }

  @Test func detectsUltraWideScreens() {
    #expect(WindowGeometry.isUltraWide(CGRect(x: 0, y: 0, width: 5120, height: 1440)))
    #expect(!WindowGeometry.isUltraWide(screen))
  }
}

@Suite struct ActionArgumentTests {
  @Test func keepsQuotedOnAndOffAsStrings() throws {
    let config = try HotkeyConfig.parse(
      """
      global:
        - key: w
          action: usb.officeAutomation
          args: [office_call, "on", 'off', true, 0.8]
      """)
    guard case .named(_, let arguments) = config.global[0].action else {
      Issue.record("not a named action")
      return
    }
    #expect(arguments == [.string("office_call"), .string("on"), .string("off"), .bool(true), .number(0.8)])
  }
}
