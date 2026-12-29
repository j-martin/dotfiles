import CoreGraphics
import Foundation
import NailgunCore
import NailgunFoundation
import Testing
import Yams

struct MeshInputGeometryTests {
  /// A 1440×900 main display with a 1920×1080 one on its left, their tops aligned.
  let geometry = MeshInputGeometry(displays: [
    CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -1920, y: 0, width: 1920, height: 1080),
  ])

  @Test func crossesWhenPushedAgainstAnEdgeWithANeighbor() {
    let point = CGPoint(x: 1439, y: 450)
    let push = CGVector(dx: 5, dy: 0)
    #expect(geometry.crossing(at: point, delta: push, neighbors: [.right], blockCorners: true) == .right)
    #expect(geometry.crossing(at: point, delta: push, neighbors: [.left], blockCorners: true) == nil)
    #expect(
      geometry.crossing(at: point, delta: CGVector(dx: -5, dy: 0), neighbors: [.right], blockCorners: true) == nil)
    #expect(
      geometry.crossing(at: CGPoint(x: 1000, y: 450), delta: push, neighbors: [.right], blockCorners: true) == nil)
  }

  @Test func tellsWhichEdgeThePointerIsPushedAgainst() {
    #expect(geometry.pushed(at: CGPoint(x: 1439, y: 5), delta: CGVector(dx: 3, dy: 0)) == .right)
    #expect(geometry.pushed(at: CGPoint(x: 700, y: 0), delta: CGVector(dx: 0, dy: -3)) == .top)
    #expect(geometry.pushed(at: CGPoint(x: 700, y: 400), delta: CGVector(dx: 3, dy: 0)) == nil)
  }

  @Test func doesNotCrossIntoAnotherDisplay() {
    let point = CGPoint(x: 0, y: 450)
    let push = CGVector(dx: -5, dy: 0)
    #expect(geometry.crossing(at: point, delta: push, neighbors: [.left], blockCorners: true) == nil)
    #expect(
      geometry.crossing(at: CGPoint(x: -1920, y: 500), delta: push, neighbors: [.left], blockCorners: true) == .left)
  }

  @Test func theCornersKeepThePointerUnlessAllowed() {
    let corner = CGPoint(x: 1439, y: 5)
    let push = CGVector(dx: 5, dy: 0)
    #expect(geometry.crossing(at: corner, delta: push, neighbors: [.right], blockCorners: true) == nil)
    #expect(geometry.crossing(at: corner, delta: push, neighbors: [.right], blockCorners: false) == .right)
  }

  @Test func aPositionAlongAnEdgeMapsBackToAPoint() {
    let position = geometry.position(of: CGPoint(x: 1439, y: 540), side: .right)
    #expect(position == 0.5)
    let point = geometry.point(on: .left, at: position, inset: 1)
    #expect(point == CGPoint(x: -1919, y: 539.5))
    #expect(geometry.point(on: .right, at: 0.5, inset: 1) == CGPoint(x: 1438, y: 539.5))
  }

  @Test func aPointerMovedOutThroughTheEdgeBackGoesBack() {
    let start = CGPoint(x: 1435, y: 540)
    #expect(
      geometry.move(from: start, by: CGVector(dx: 2, dy: 0), back: .right, buttonsHeld: false)
        == .to(CGPoint(x: 1437, y: 540)))
    #expect(
      geometry.move(from: start, by: CGVector(dx: 10, dy: 0), back: .right, buttonsHeld: false) == .back(0.5))
    #expect(
      geometry.move(from: start, by: CGVector(dx: 10, dy: 0), back: .right, buttonsHeld: true)
        == .to(CGPoint(x: 1439, y: 540)))
    #expect(
      geometry.move(from: start, by: CGVector(dx: 10, dy: 0), back: .top, buttonsHeld: false)
        == .to(CGPoint(x: 1439, y: 540)))
  }

  @Test func aPointerMovedToAnotherDisplayGoesThere() {
    #expect(
      geometry.move(from: CGPoint(x: 2, y: 100), by: CGVector(dx: -10, dy: 0), back: .right, buttonsHeld: false)
        == .to(CGPoint(x: -8, y: 100)))
  }
}

struct MeshInputEventTests {
  @Test func everyEventGoesThroughItsArguments() {
    let events: [MeshInputEvent] = [
      .enter(position: 0.25, flags: 0x10_0000), .move(dx: 1.5, dy: -3), .button(number: 1, down: true, clicks: 2),
      .scroll(dy: -12, dx: 3, continuous: true, phase: 2, momentum: 0),
      .key(code: 0, down: true, autorepeat: false, flags: 0x2_0000), .flags(code: 56, flags: 0x2_0002),
      .media(data1: 0x10_0A00), .held(keys: [0, 12], flags: 0), .held(keys: [], flags: 0x8_0000), .leave,
      .back(position: 0.75), .takeover, .refused, .alive, .place(side: .left), .place(side: nil),
      .enable(side: .right), .disable,
    ]
    for event in events {
      #expect(MeshInputEvent(arguments: event.arguments) == event)
    }
  }

  @Test func readsNoEventFromOtherArguments() {
    #expect(MeshInputEvent(arguments: []) == nil)
    #expect(MeshInputEvent(arguments: ["jump"]) == nil)
    #expect(MeshInputEvent(arguments: ["move", "1"]) == nil)
    #expect(MeshInputEvent(arguments: ["held", "0", "x"]) == nil)
    #expect(MeshInputEvent(arguments: ["place", "east"]) == nil)
  }
}

struct MeshInputPressedTests {
  @Test func staleKeysAreThoseTheOtherMacNoLongerHolds() {
    var pressed = MeshInputPressed()
    pressed.key(0, down: true)
    pressed.key(12, down: true)
    pressed.key(13, down: true)
    pressed.key(13, down: false)
    #expect(pressed.stale(given: [12]) == [0])
  }

  @Test func aModifierIsReleasedUnlessItsTwinIsHeld() {
    var pressed = MeshInputPressed()
    let leftDown = pressed.modifier(56, flags: 0x2_0000)
    let rightDown = pressed.modifier(60, flags: 0x2_0000)
    #expect(leftDown && rightDown)
    #expect(pressed.flags(releasing: 56) == 0x2_0000)
    let rightUp = !pressed.modifier(60, flags: 0)
    #expect(rightUp)
    #expect(pressed.modifiers == [56])
    #expect(pressed.flags(releasing: 56) == 0)
  }

  @Test func onlyARealMoveTakesTheMacBack() {
    var takeover = MeshInputTakeover()
    let nudge = takeover.move(dx: 1, dy: 1, at: 10)
    let later = takeover.move(dx: 1, dy: 0, at: 11)
    let more = takeover.move(dx: 2, dy: 2, at: 11.1)
    #expect(!nudge && !later && more)
  }
}

struct MeshInputSettingsTests {
  @Test func readsTheNeighborsByEdge() throws {
    let settings = try YAMLDecoder().decode(
      MeshInputSettings.self, from: "neighbors: {right: studio, top: box}\nmodifier: shift\n")
    #expect(settings.neighbors == [.right: "studio", .top: "box"])
    #expect(settings.side(of: "studio") == .right)
    #expect(settings.side(of: "pi") == nil)
    #expect(settings.modifier == .shift)
    #expect(settings.blockCorners)
    #expect(settings.speed == 1)
    #expect(settings.text() == "right: studio\ntop: box\nCrossing while holding shift")
  }

  @Test func refusesAnEdgeThatIsNone() {
    #expect(throws: DecodingError.self) {
      try YAMLDecoder().decode(MeshInputSettings.self, from: "neighbors: {east: studio}\n")
    }
  }

  @Test func placedMacsWinOverTheSetting() {
    let settings = MeshInputSettings(neighbors: [.right: "studio", .left: "box"])
    let placed = settings.placing([.top: "studio", .left: "pi"])
    #expect(placed.neighbors == [.top: "studio", .left: "pi"])
  }

  @Test func aMacPlacedAgainLeavesItsFormerEdge() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = MeshInputStore(storePath: directory.appendingPathComponent("store.sqlite").path)
    try store.place("studio", at: .right)
    try store.place("box", at: .left)
    try store.place("studio", at: .left)
    #expect(store.neighbors == [.left: "studio"])
    try store.set(off: true)
    #expect(store.neighbors == [.left: "studio"])
    try store.place("studio", at: nil)
    #expect(store.neighbors.isEmpty)
    #expect(store.isOff)
  }

  @Test func theSwitchIsOnUntilTurnedOff() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let input = MeshInputStore(storePath: directory.appendingPathComponent("store.sqlite").path)
    #expect(!input.isOff)
    try input.set(off: true)
    #expect(input.isOff)
    try input.set(off: false)
    #expect(!input.isOff)
  }
}

struct MeshClipboardTests {
  @Test func asksOnlyBetweenKinds() {
    let clip = MeshClipboard.Clip(env: "work", text: "hello")
    #expect(clip.asks(here: "personal"))
    #expect(!clip.asks(here: "work"))
    #expect(MeshClipboard.Clip(reply: clip.reply) == clip)
    #expect(MeshClipboard.Clip(reply: ["work"]) == nil)
  }

  @Test func previewsTheFirstLine() {
    #expect(MeshClipboard.Clip(env: "work", text: "first\nsecond\nthird").preview() == "first (+2 lines)")
    #expect(MeshClipboard.Clip(env: "work", text: "abcdef").preview(limit: 3) == "abc…")
  }
}
