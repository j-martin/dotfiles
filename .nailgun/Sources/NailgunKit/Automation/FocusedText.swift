import AppKit
import Foundation

/// The text around the cursor of the focused text field, through Accessibility: terminals and Emacs do not expose it.
/// Every call blocks on the focused app, at most `timeout` seconds: call it on a background queue.
package enum FocusedText {
  private static let timeout: Float = 0.5

  /// Returns up to `limit` characters (UTF-16 units) before the cursor, nil when the focused app does not expose them.
  package static func before(limit: Int = 200) -> String? {
    guard let (element, range) = focusedRange() else {
      return nil
    }
    let start = max(0, range.location - limit)
    return string(element, CFRange(location: start, length: range.location - start))
  }

  /// Selects `expected` when it is right before the cursor, nothing being selected, so a paste replaces it; returns
  /// whether it did. Nothing changes when the focused app does not expose its text or `expected` is not there.
  package static func selectBefore(_ expected: String) -> Bool {
    let length = expected.utf16.count
    guard length > 0, let (element, range) = focusedRange(), range.length == 0, range.location >= length else {
      return false
    }
    let target = CFRange(location: range.location - length, length: length)
    guard string(element, target) == expected, var selection = Optional(target),
      let value = AXValueCreate(.cfRange, &selection)
    else {
      return false
    }
    return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
  }

  /// Returns the focused element and its selected range.
  private static func focusedRange() -> (AXUIElement, CFRange)? {
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, timeout)
    guard let element: AXUIElement = Accessibility.value(system, kAXFocusedUIElementAttribute),
      let value: AXValue = Accessibility.value(element, kAXSelectedTextRangeAttribute)
    else {
      return nil
    }
    var range = CFRange()
    guard AXValueGetValue(value, .cfRange, &range) else {
      return nil
    }
    return (element, range)
  }

  /// Returns the text of `element` in `range`.
  private static func string(_ element: AXUIElement, _ range: CFRange) -> String? {
    var range = range
    guard let parameter = AXValueCreate(.cfRange, &range) else {
      return nil
    }
    var result: CFTypeRef?
    guard
      AXUIElementCopyParameterizedAttributeValue(
        element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &result) == .success
    else {
      return nil
    }
    return result as? String
  }
}
