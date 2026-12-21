import AppKit
import CoreGraphics

/// Posts key presses to the focused app, marked so the key monitor ignores them.
package enum KeyPoster {
  /// Stored in the `eventSourceUserData` field of the posted events.
  package static let marker: Int64 = 0x6E61_696C_676E  // "nailgn"

  static let space: CGKeyCode = 49
  static let tab: CGKeyCode = 48
  package static let delete: CGKeyCode = 51
  static let left: CGKeyCode = 123
  static let v: CGKeyCode = 9

  private static let source = CGEventSource(stateID: .privateState)

  /// Posts a press and release of `key` with `flags`.
  package static func press(_ key: CGKeyCode, flags: CGEventFlags = []) {
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else {
        continue
      }
      event.flags = flags
      event.setIntegerValueField(.eventSourceUserData, value: marker)
      event.post(tap: .cghidEventTap)
    }
  }

  /// Posts `count` presses of `key`.
  package static func press(_ key: CGKeyCode, count: Int) {
    for _ in 0..<max(0, count) {
      press(key)
    }
  }

  /// Types the spaces and tabs of `text` as key presses, since some apps handle typed text after later key presses.
  static func typeSpaces(_ text: String) {
    for character in text {
      press(character == "\t" ? tab : space)
    }
  }

  /// Pastes into the focused app.
  package static func paste() {
    press(v, flags: .maskCommand)
  }

  /// Returns whether `event` was posted by this process.
  package static func isOwn(_ event: CGEvent) -> Bool {
    return event.getIntegerValueField(.eventSourceUserData) == marker
  }
}
