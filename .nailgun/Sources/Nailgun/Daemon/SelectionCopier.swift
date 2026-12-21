import AppKit
import ApplicationServices
import NailgunCore
import NailgunKit

/// Copies the text selected with the mouse in any app, like iTerm and Herdr: after a drag, a double or triple click or
/// a shift click, reads the selection through Accessibility in the background, or presses ⌘C in the apps listed for
/// it, leaving out editable text, so selecting a text to replace it with a paste still pastes the clipboard.
final class SelectionCopier {
  /// Seconds left to the app to update its selection after the click.
  private static let settleDelay = 0.08
  private static let queue = DispatchQueue(label: "nailgun.selection-copier", qos: .userInitiated)

  private var config = AutoCopySelectionConfig()
  /// `enabled` of the last settings, nil before them.
  private var setting: Bool?
  private var exceptions = ClipboardExceptions()
  private var tap: CFMachPort?
  private var downPoint = CGPoint.zero
  /// Called before ⌘C copies a selection, so the history flags the copy.
  var onCopyKey: (() -> Void)?

  /// Whether selections are copied.
  var enabled: Bool { config.enabled }

  /// Applies the settings, turning the copying on or off when `enabled` changed since the previous ones.
  func configure(_ config: AutoCopySelectionConfig, exceptions: ClipboardExceptions) {
    let enabled = setting == config.enabled ? self.config.enabled : config.enabled
    setting = config.enabled
    self.config = config
    self.config.enabled = enabled
    self.exceptions = exceptions
    setActive(enabled)
  }

  /// Turns the copying on or off until the setting changes.
  func toggle() {
    config.enabled.toggle()
    setActive(config.enabled)
  }

  private func setActive(_ active: Bool) {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: active)
      return
    }
    if active {
      start()
    }
  }

  private func start() {
    let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, info in
      // swift-format-ignore: NeverForceUnwrap
      let owner = Unmanaged<SelectionCopier>.fromOpaque(info!).takeUnretainedValue()
      owner.handle(type: type, event: event)
      return Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: CGEventMask(mask), callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      Output.log("Could not tap the clicks to copy selections, is Accessibility granted?", level: "warning")
      return
    }
    self.tap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  private func handle(type: CGEventType, event: CGEvent) {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let tap, config.enabled {
        CGEvent.tapEnable(tap: tap, enable: true)
      }
    case .leftMouseDown:
      downPoint = event.location
    case .leftMouseUp:
      let clickCount = Int(event.getIntegerValueField(.mouseEventClickState))
      guard
        AutoCopySelection.selects(
          from: downPoint, to: event.location, clickCount: clickCount, shift: event.flags.contains(.maskShift))
      else {
        return
      }
      let app = NSWorkspace.shared.frontmostApplication
      guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
        return
      }
      let method = AutoCopySelection.method(app: app?.bundleIdentifier, config: config, exceptions: exceptions)
      if method != .skip {
        copy(method)
      }
    default:
      break
    }
  }

  private func copy(_ method: AutoCopySelection.Method) {
    Self.queue.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
      let selection = Self.selection()
      DispatchQueue.main.async {
        switch selection {
        case .text(let text):
          if text != Pasteboard.text() {
            Pasteboard.writeSelection(text)
          }
        case .unavailable where method == .accessibilityOrCopy:
          self?.onCopyKey?()
          KeyPoster.press(8, flags: .maskCommand)  // C
        case .unavailable, .none:
          break
        }
      }
    }
  }

  private enum Read {
    case text(String)
    /// Nothing selected, or editable text.
    case none
    /// The app does not expose its selection.
    case unavailable
  }

  /// Reads the selected text of the focused element, none in editable text, secure fields included.
  private static func selection() -> Read {
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.5)
    guard let element: AXUIElement = Accessibility.value(system, kAXFocusedUIElementAttribute) else {
      return .unavailable
    }
    AXUIElementSetMessagingTimeout(element, 0.5)
    guard let text: String = Accessibility.value(element, kAXSelectedTextAttribute) else {
      return .unavailable
    }
    var settable = DarwinBoolean(false)
    let editable =
      AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
      && settable.boolValue
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !editable else {
      return .none
    }
    return .text(text)
  }
}
