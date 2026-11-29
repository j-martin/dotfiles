import AppKit
import NailgunCore

/// Short messages in a rounded box at the top of the main screen, just under the menu bar and the notch, stacked
/// downward when several are shown.
final class Alert {
  private static var shown: [Alert] = []

  private let panel: NSPanel

  private init(_ message: String) {
    let label = NSTextField(labelWithString: message)
    label.font = .systemFont(ofSize: 20)
    label.textColor = .white
    label.alignment = .center
    label.maximumNumberOfLines = 0
    label.preferredMaxLayoutWidth = 900
    let size = label.fittingSize
    let frame = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height + 24)
    panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .statusBar
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
    let box = NSView(frame: frame)
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
    box.layer?.cornerRadius = 10
    label.frame = NSRect(x: 20, y: 12, width: size.width, height: size.height)
    box.addSubview(label)
    panel.contentView = box
  }

  /// Shows `message` for `seconds`, and returns the alert, to close it earlier.
  @discardableResult
  static func show(_ message: String, seconds: TimeInterval = 2) -> Alert {
    let alert = Alert(message)
    shown.append(alert)
    layout()
    alert.panel.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak alert] in
      alert?.close()
    }
    return alert
  }

  /// Closes the alert.
  func close() {
    panel.orderOut(nil)
    Alert.shown.removeAll { $0 === self }
    Alert.layout()
  }

  private static func layout() {
    guard let screen = NSScreen.main else {
      return
    }
    let origins = AlertLayout.origins(
      sizes: shown.map(\.panel.frame.size), frame: screen.frame, visibleTop: screen.visibleFrame.maxY,
      safeTop: screen.safeAreaInsets.top, gap: 8)
    for (alert, origin) in zip(shown, origins) {
      alert.panel.setFrameOrigin(origin)
    }
  }
}
