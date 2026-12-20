import CoreGraphics
import Foundation
import NailgunCore
import Testing
import Yams

struct AlertSettingsTests {
  private let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)

  @Test func showsAwayFromTheCaretByDefaultWithHerdrOnTop() {
    let settings = AlertSettings()
    #expect(settings.placement(bundleID: "com.apple.TextEdit", name: "TextEdit") == .caret)
    #expect(settings.placement(bundleID: "dev.herdr.app", name: "Herdr") == .top)
  }

  @Test func overridesByBundleIdentifierThenName() throws {
    let settings = try YAMLDecoder().decode(
      AlertSettings.self, from: "placement: bottom\napps:\n  Slack: top\n  com.apple.Safari: caret\n")
    #expect(settings.placement(bundleID: "com.tinyspeck.slackmacgap", name: "Slack") == .top)
    #expect(settings.placement(bundleID: "com.apple.Safari", name: "Safari") == .caret)
    #expect(settings.placement(bundleID: "dev.herdr.app", name: "Herdr") == .bottom)
    #expect(settings.placement(bundleID: nil, name: nil) == .bottom)
  }

  @Test func caretPlacementGoesToTheOtherHalfElseTheBottom() {
    #expect(AlertPlacement.caret.edge(caretY: 100, frame: frame) == .top)
    #expect(AlertPlacement.caret.edge(caretY: 700, frame: frame) == .bottom)
    #expect(AlertPlacement.caret.edge(caretY: nil, frame: frame) == .bottom)
  }

  @Test func fixedPlacementsIgnoreTheCaret() {
    #expect(AlertPlacement.top.edge(caretY: 700, frame: frame) == .top)
    #expect(AlertPlacement.bottom.edge(caretY: 100, frame: frame) == .bottom)
  }
}
