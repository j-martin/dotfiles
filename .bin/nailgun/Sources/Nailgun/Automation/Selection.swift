import AppKit
import ApplicationServices

/// The selected text of the focused app: through Accessibility, else by copying it, never
/// returning stale clipboard content.
enum Selection {
  /// Calls `completion` on the main queue with the selected text, empty when nothing is selected.
  static func text(completion: @escaping (String) -> Void) {
    if let text = accessibilityText() {
      completion(text)
      return
    }
    let pasteboard = NSPasteboard.general
    let before = pasteboard.changeCount
    let snapshot = Pasteboard.snapshot()
    KeyPoster.press(8, flags: .maskCommand)  // C
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      guard pasteboard.changeCount != before else {
        completion("")
        return
      }
      let text = pasteboard.string(forType: .string) ?? ""
      Pasteboard.restore(snapshot)
      completion(text)
    }
  }

  /// Calls `completion` with the selected text, or the clipboard text when nothing is selected, and where it comes
  /// from: `selection` or `clipboard`.
  static func textOrClipboard(completion: @escaping (String, String) -> Void) {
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
