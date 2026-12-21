import AppKit
import ApplicationServices
import NailgunCore

@_silgen_name("_AXUIElementGetWindow")
private func axWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// A window of another app, through the Accessibility API, its frame in global coordinates with the origin at the top
/// left of the main screen, like `CGWarpMouseCursorPosition`.
package struct Window {
  package let element: AXUIElement
  package let pid: pid_t

  package init(
    element: AXUIElement,
    pid: pid_t
  ) {
    self.element = element
    self.pid = pid
  }

  /// The focused window of the frontmost app.
  package static func focused() -> Window? {
    guard let app = NSWorkspace.shared.frontmostApplication else {
      return nil
    }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 1)
    guard let window: AXUIElement = Accessibility.value(element, kAXFocusedWindowAttribute) else {
      return nil
    }
    return Window(element: window, pid: app.processIdentifier)
  }

  package var id: CGWindowID {
    var id: CGWindowID = 0
    _ = axWindowID(element, &id)
    return id
  }

  package var title: String {
    return Accessibility.value(element, kAXTitleAttribute) ?? ""
  }

  var isStandard: Bool {
    return (Accessibility.value(element, kAXSubroleAttribute) as String?) == (kAXStandardWindowSubrole as String)
  }

  package var frame: CGRect {
    get {
      var position = CGPoint.zero
      var size = CGSize.zero
      if let value: AXValue = Accessibility.value(element, kAXPositionAttribute) {
        AXValueGetValue(value, .cgPoint, &position)
      }
      if let value: AXValue = Accessibility.value(element, kAXSizeAttribute) {
        AXValueGetValue(value, .cgSize, &size)
      }
      return CGRect(origin: position, size: size)
    }
    nonmutating set {
      var position = newValue.origin
      var size = newValue.size
      // Apps with AXEnhancedUserInterface on, like Chromium ones once something reads their Accessibility tree, apply
      // moves and resizes late and drop the ones that follow, so it is off while setting the frame.
      let app = AXUIElementCreateApplication(pid)
      let enhanced = (Accessibility.value(app, "AXEnhancedUserInterface") as Bool?) == true
      if enhanced {
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
      }
      defer {
        if enhanced {
          AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
      }
      // Moved first, so the size fits the destination screen, and again since some apps refuse a size past the
      // screen edge.
      for _ in 0..<2 {
        if let value = AXValueCreate(.cgPoint, &position) {
          AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
        if let value = AXValueCreate(.cgSize, &size) {
          AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
      }
    }
  }

  /// The visible frame of the screen with most of the window.
  var screen: CGRect {
    return Screens.containing(frame)
  }

  /// Brings the window to the front of its app and activates the app.
  package func focus() {
    AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
    NSRunningApplication(processIdentifier: pid)?.activate()
  }

  /// The standard windows of the app with `pid`.
  package static func all(pid: pid_t) -> [Window] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    let windows: [AXUIElement] = Accessibility.value(app, kAXWindowsAttribute) ?? []
    return windows.map { Window(element: $0, pid: pid) }.filter(\.isStandard)
  }
}

/// Reads Accessibility attributes.
package enum Accessibility {
  /// Returns the `attribute` of `element` as `T`, nil when missing or of another type.
  package static func value<T>(_ element: AXUIElement, _ attribute: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
      return nil
    }
    return value as? T
  }

  /// Returns whether the app with `pid` answers an Accessibility request within `timeout` seconds, like
  /// the app guard.
  package static func isResponsive(pid: pid_t, timeout: Float = 0.5) -> Bool {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, timeout)
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
    return error != .cannotComplete
  }
}

/// Screens in the coordinates of `Window`.
package enum Screens {
  /// The visible frames of the screens, in `NSScreen.screens` order.
  package static var visibleFrames: [CGRect] {
    let height = NSScreen.screens.first?.frame.height ?? 0
    return NSScreen.screens.map { screen in
      let visible = screen.visibleFrame
      return CGRect(x: visible.minX, y: height - visible.maxY, width: visible.width, height: visible.height)
    }
  }

  /// The visible frame of the screen with most of `frame`.
  static func containing(_ frame: CGRect) -> CGRect {
    let frames = visibleFrames
    return frames.max { area($0.intersection(frame)) < area($1.intersection(frame)) } ?? frames.first ?? .zero
  }

  private static func area(_ rect: CGRect) -> CGFloat {
    return rect.isNull ? 0 : rect.width * rect.height
  }
}

/// Window positions.
enum WindowActions {
  /// Frames before a single position was applied, by window and position, to toggle back.
  private static var previousFrames: [String: CGRect] = [:]
  /// The position last applied to each window, to keep cycling when the app gave it another frame.
  private static var applied: [CGWindowID: WindowGeometry.AppliedPosition] = [:]

  /// Moves the focused window to the next of `positions`, or of `ultraWide` on an ultra wide screen. A single position
  /// toggles with the frame the window had before.
  static func position(_ positions: [[Double]], ultraWide: [[Double]]?) {
    guard let window = Window.focused() else {
      return
    }
    let screen = window.screen
    let candidates = WindowGeometry.isUltraWide(screen) ? (ultraWide ?? positions) : positions
    let id = window.id
    let current = WindowGeometry.index(of: window.frame, among: candidates, in: screen, applied: applied[id])
    if candidates.count == 1 {
      let key = "\(id) \(candidates[0])"
      if current != nil, let previous = previousFrames.removeValue(forKey: key) {
        window.frame = previous
        applied[id] = nil
        pointAtTitle(window.frame)
        return
      }
      previousFrames[key] = window.frame
    }
    let index = WindowGeometry.nextIndex(after: current, count: candidates.count)
    window.frame = WindowGeometry.frame(unit: candidates[index], in: screen)
    applied[id] = WindowGeometry.AppliedPosition(positions: candidates, index: index, frame: window.frame)
    pointAtTitle(window.frame)
  }

  /// Moves the focused window by one cell of the 10 by 4 grid.
  static func push(dx: Int, dy: Int) {
    guard let window = Window.focused() else {
      return
    }
    window.frame = WindowGeometry.push(window.frame, in: window.screen, dx: dx, dy: dy)
  }

  /// Moves the focused window to the previous screen, at the same place relative to the screen.
  static func previousScreen() {
    guard let window = Window.focused() else {
      return
    }
    let screens = Screens.visibleFrames
    let current = window.screen
    guard screens.count > 1, let index = screens.firstIndex(of: current) else {
      return
    }
    let target = screens[(index + screens.count - 1) % screens.count]
    let unit = WindowGeometry.unit(of: window.frame, in: current)
    window.frame = WindowGeometry.frame(unit: unit.map { min($0, 1) }, in: target)
    pointAtTitle(window.frame)
  }

  /// Puts the mouse pointer near the top left of `frame`.
  static func pointAtTitle(_ frame: CGRect) {
    CGWarpMouseCursorPosition(CGPoint(x: frame.minX + frame.width / 5, y: frame.minY + frame.height / 5))
  }
}
