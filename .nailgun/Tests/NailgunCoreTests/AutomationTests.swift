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
    #expect(config.global[0].action == .app("Slack"))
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
            - {key: i, action: audio.changeVolume, args: [-5], exit: true}
      """)
    #expect(config.apps["Messages"]?[0].action == .remap(KeyChord(modifiers: [.cmd], key: "f")))
    let binding = try #require(config.modes.first?.bindings.first)
    #expect(binding.action == .named("audio.changeVolume", arguments: [.number(-5)]))
    #expect(binding.exitsMode)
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

  @Test func labelsShowModifierSymbols() {
    #expect(KeyChord(modifiers: [.ctrl, .cmd], key: "space").label == "⌘⌃Space")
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
    #expect(WindowGeometry.next(after: [0.2, 0.2, 0.3, 0.3], in: positions) == positions[0])
    #expect(WindowGeometry.next(after: positions[0], in: positions) == positions[1])
    #expect(WindowGeometry.next(after: positions[1], in: positions) == positions[0])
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
