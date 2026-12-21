import AppKit
import Carbon
import CoreGraphics
import NailgunCore

/// Watches key presses and clicks with a listen-only event tap, which never delays them.
package final class KeyMonitor {
  /// A key press: its virtual key code, typed characters, and whether command, control, option or fn were held.
  package struct Key {
    package var keyCode: Int64
    package var characters: String
    package var hasModifiers: Bool
    /// Whether command was the only modifier held, e.g. for ⌘C.
    package var commandOnly = false
    /// The command, option, control and shift modifiers held.
    var modifiers: Set<Modifier> = []
  }

  private let onKey: (Key) -> Void
  private let onClick: () -> Void
  private let onMouseDown: () -> Void
  private var tap: CFMachPort?

  /// Calls `onKey` for every key typed outside secure input, `onClick` for clicks and secure input keys, and
  /// `onMouseDown` for clicks only.
  package init(onKey: @escaping (Key) -> Void, onClick: @escaping () -> Void, onMouseDown: @escaping () -> Void) {
    self.onKey = onKey
    self.onClick = onClick
    self.onMouseDown = onMouseDown
  }

  /// Starts the tap on the main run loop, returning false when macOS refused it, e.g. without Accessibility access.
  package func start() -> Bool {
    let mask =
      (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue)
      | (1 << CGEventType.rightMouseDown.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, info in
      let monitor = Unmanaged<KeyMonitor>.fromOpaque(info!).takeUnretainedValue()
      monitor.handle(type: type, event: event)
      return Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: CGEventMask(mask), callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      return false
    }
    self.tap = tap
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  private static func modifiers(_ flags: CGEventFlags) -> Set<Modifier> {
    let masks: [(CGEventFlags, Modifier)] = [
      (.maskCommand, .cmd), (.maskAlternate, .alt), (.maskControl, .ctrl), (.maskShift, .shift),
    ]
    return Set(masks.filter { flags.contains($0.0) }.map(\.1))
  }

  private func handle(type: CGEventType, event: CGEvent) {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      Output.log("Key monitor was disabled, restarting it", level: "warning")
      if let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
      }
    case .keyDown:
      if KeyPoster.isOwn(event) {
        return
      }
      if IsSecureEventInputEnabled() {
        onClick()
        return
      }
      let flags = event.flags
      let hasModifiers =
        flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate)
        || flags.contains(.maskSecondaryFn)
      var length = 0
      var characters = [UniChar](repeating: 0, count: 8)
      event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &characters)
      onKey(
        Key(
          keyCode: event.getIntegerValueField(.keyboardEventKeycode),
          characters: String(utf16CodeUnits: characters, count: length),
          hasModifiers: hasModifiers,
          commandOnly: flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn])
            == .maskCommand,
          modifiers: Self.modifiers(flags)))
    default:
      onClick()
      onMouseDown()
    }
  }
}
