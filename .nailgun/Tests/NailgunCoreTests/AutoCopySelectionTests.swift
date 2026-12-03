import Foundation
import Testing

@testable import NailgunCore

@Suite struct AutoCopySelectionTests {
  private let enabled = AutoCopySelectionConfig(enabled: true, copyApps: ["com.example.electron"])

  @Test func aDragSelects() {
    #expect(AutoCopySelection.selects(from: .zero, to: CGPoint(x: 10, y: 0), clickCount: 1, shift: false))
  }

  @Test func aClickDoesNotSelect() {
    #expect(!AutoCopySelection.selects(from: .zero, to: CGPoint(x: 1, y: 1), clickCount: 1, shift: false))
  }

  @Test func aDoubleClickSelects() {
    #expect(AutoCopySelection.selects(from: .zero, to: .zero, clickCount: 2, shift: false))
  }

  @Test func aShiftClickSelects() {
    #expect(AutoCopySelection.selects(from: .zero, to: .zero, clickCount: 1, shift: true))
  }

  @Test func readsThroughAccessibility() {
    #expect(AutoCopySelection.method(app: "com.apple.Safari", config: enabled, exceptions: .init()) == .accessibility)
  }

  @Test func copiesTheListedApps() {
    #expect(
      AutoCopySelection.method(app: "com.example.electron", config: enabled, exceptions: .init())
        == .accessibilityOrCopy)
  }

  @Test func skipsTerminals() {
    #expect(AutoCopySelection.method(app: "dev.herdr.app", config: enabled, exceptions: .init()) == .skip)
  }

  @Test func skipsTheExceptions() {
    let exceptions = ClipboardExceptions(apps: ["com.1password.1password"])
    #expect(AutoCopySelection.method(app: "com.1password.1password", config: enabled, exceptions: exceptions) == .skip)
  }

  @Test func skipsWhenDisabled() {
    #expect(AutoCopySelection.method(app: "com.apple.Safari", config: .init(), exceptions: .init()) == .skip)
  }

  @Test func readsTheSettings() throws {
    let config = try JSONDecoder().decode(
      AutoCopySelectionConfig.self, from: Data(#"{"enabled": true, "copyApps": ["a"]}"#.utf8))
    #expect(config == AutoCopySelectionConfig(enabled: true, copyApps: ["a"]))
  }
}

@Suite struct SelectedClipTests {
  @Test func keepsTheSelectedFlag() throws {
    let entry = ClipboardEntry(text: "a", date: Date(timeIntervalSince1970: 0), selected: true)
    let decoded = try JSONDecoder().decode(ClipboardEntry.self, from: JSONEncoder().encode(entry))
    #expect(decoded.selected)
  }
}
