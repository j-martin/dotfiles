import AppKit
import ApplicationServices

/// The selected text of the focused app: through Accessibility, else by copying it, never
/// returning stale clipboard content.
package enum Selection {
  /// Calls `completion` on the main queue with the selected text, empty when nothing is selected.
  package static func text(completion: @escaping (String) -> Void) {
    if let text = accessibilityText() {
      completion(text)
      return
    }
    let pasteboard = NSPasteboard.general
    let before = pasteboard.changeCount
    let snapshot = Pasteboard.snapshot()
    KeyPoster.press(8, flags: .maskCommand)  // C
    waitForCopy(changeCount: before, deadline: Date().addingTimeInterval(0.15)) { copied in
      guard copied else {
        completion("")
        return
      }
      let text = pasteboard.string(forType: .string) ?? ""
      Pasteboard.restore(snapshot)
      completion(text)
    }
  }

  /// Calls `completion` on the main queue as soon as the pasteboard changes from `changeCount`, with true, or with
  /// false at `deadline`, checking every 10 ms.
  private static func waitForCopy(changeCount: Int, deadline: Date, completion: @escaping (Bool) -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
      if NSPasteboard.general.changeCount != changeCount {
        completion(true)
      } else if Date() >= deadline {
        completion(false)
      } else {
        waitForCopy(changeCount: changeCount, deadline: deadline, completion: completion)
      }
    }
  }

  /// Calls `completion` with the selected text, or the clipboard text when nothing is selected, and where it comes
  /// from: `selection` or `clipboard`.
  package static func textOrClipboard(completion: @escaping (String, String) -> Void) {
    text { selected in
      if !selected.isEmpty {
        completion(selected, "selection")
      } else {
        completion(Pasteboard.text(), "clipboard")
      }
    }
  }

  // Emacs does not expose its region through Accessibility.
  private static func accessibilityText() -> String? {
    guard let app = NSWorkspace.shared.frontmostApplication, app.localizedName != "Emacs" else {
      return nil
    }
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.5)
    guard let element: AXUIElement = Accessibility.value(system, kAXFocusedUIElementAttribute),
      let text: String = Accessibility.value(element, kAXSelectedTextAttribute), !text.isEmpty
    else {
      return nil
    }
    return text
  }
}

/// Where the text cursor of the focused app is, through Accessibility.
package enum Caret {
  /// Calls `completion` on the main queue with the bottom left of the text cursor in screen coordinates, nil when the
  /// focused app does not expose it. Asks Accessibility on a background queue.
  package static func point(completion: @escaping (NSPoint?) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      let rect = accessibilityRect()
      DispatchQueue.main.async {
        completion(rect.map(screenPoint))
      }
    }
  }

  /// Returns the frame of the text cursor, with the origin at the top left of the main screen.
  private static func accessibilityRect() -> CGRect? {
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.5)
    guard let element: AXUIElement = Accessibility.value(system, kAXFocusedUIElementAttribute),
      let range: AXValue = Accessibility.value(element, kAXSelectedTextRangeAttribute)
    else {
      return nil
    }
    var bounds: CFTypeRef?
    guard
      AXUIElementCopyParameterizedAttributeValue(
        element, kAXBoundsForRangeParameterizedAttribute as CFString, range, &bounds) == .success,
      let value = bounds, CFGetTypeID(value) == AXValueGetTypeID()
    else {
      return nil
    }
    var rect = CGRect.zero
    // swift-format-ignore: NeverForceUnwrap
    guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.origin != .zero || rect.height > 0 else {
      return nil
    }
    return rect
  }

  /// Returns the bottom left of `rect`, with the origin at the top left of the main screen, in screen coordinates.
  private static func screenPoint(_ rect: CGRect) -> NSPoint {
    let height = NSScreen.screens.first?.frame.height ?? 0
    return NSPoint(x: rect.minX, y: height - rect.maxY)
  }
}
