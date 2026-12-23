import Foundation

/// What the keyboard and mouse lent to this Mac hold down here: the keys, modifiers and buttons pressed and not
/// released yet, so they are all released when the keyboard and mouse go back, and a key whose release got lost is
/// released at the next `MeshInputEvent.held`.
public struct MeshInputPressed: Equatable, Sendable {
  /// The flag of each modifier key code (`CGEventFlags`: shift, control, option, command, fn).
  static let modifierFlags: [Int: UInt64] = [
    56: 0x2_0000, 60: 0x2_0000, 59: 0x4_0000, 62: 0x4_0000, 58: 0x8_0000, 61: 0x8_0000, 55: 0x10_0000, 54: 0x10_0000,
    63: 0x80_0000,
  ]

  public private(set) var keys: Set<Int> = []
  public private(set) var modifiers: Set<Int> = []
  public private(set) var buttons: Set<Int> = []
  /// The modifiers held, as the last event gave them.
  public private(set) var flags: UInt64 = 0

  public init() {}

  /// Records a key going down or up.
  public mutating func key(_ code: Int, down: Bool) {
    if down {
      keys.insert(code)
    } else {
      keys.remove(code)
    }
  }

  /// Records a modifier key changing, `flags` those held after; returns whether it went down.
  @discardableResult
  public mutating func modifier(_ code: Int, flags: UInt64) -> Bool {
    self.flags = flags
    guard let flag = Self.modifierFlags[code] else {
      return false
    }
    let down = flags & flag != 0
    if down {
      modifiers.insert(code)
    } else {
      modifiers.remove(code)
    }
    return down
  }

  /// Records a mouse button going down or up.
  public mutating func button(_ number: Int, down: Bool) {
    if down {
      buttons.insert(number)
    } else {
      buttons.remove(number)
    }
  }

  /// Returns the keys down here the other Mac no longer holds, given those it `held`.
  public func stale(given held: [Int]) -> [Int] {
    return keys.subtracting(held).sorted()
  }

  /// Returns the flags left once the modifier `code` is released, its own flag removed unless its twin (e.g. the other
  /// shift) is still held.
  public func flags(releasing code: Int) -> UInt64 {
    guard let flag = Self.modifierFlags[code] else {
      return flags
    }
    let twinHeld = modifiers.contains { $0 != code && Self.modifierFlags[$0] == flag }
    return twinHeld ? flags : flags & ~flag
  }

  /// Forgets everything held, once released.
  public mutating func clear() {
    self = MeshInputPressed()
  }
}

/// Tells when the keyboard or mouse of the Mac they are lent to is used there: a key, a click, a scroll, or the
/// pointer moved more than `threshold` points within `window` seconds, so a nudge of the desk does not count.
public struct MeshInputTakeover: Sendable {
  static let threshold = 3.0
  static let window: TimeInterval = 0.5

  private var moved = 0.0
  private var last: TimeInterval = 0

  public init() {}

  /// Adds a move of the pointer by `dx`, `dy` at `time` (seconds); returns whether it is now used here.
  public mutating func move(dx: Double, dy: Double, at time: TimeInterval) -> Bool {
    if time - last > Self.window {
      moved = 0
    }
    last = time
    moved += abs(dx) + abs(dy)
    return moved > Self.threshold
  }

  /// Starts over, e.g. when the keyboard and mouse are lent again.
  public mutating func reset() {
    moved = 0
    last = 0
  }
}
