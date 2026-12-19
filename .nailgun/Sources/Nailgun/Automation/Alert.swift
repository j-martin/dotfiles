import AppKit
import NailgunCore

/// Short messages in a rounded box at the top of the main screen (or the one asked for), just under the menu bar and the notch, stacked
/// downward when several are shown. Typing while they show closes those shown until typing, and moves the others to
/// the bottom of the screen, unless the text cursor is in its lower half; they go back to the top once they are all
/// closed.
final class Alert {
  private static var shown: [Alert] = []
  private static let font = NSFont.systemFont(ofSize: 20)
  /// Width of the text, wrapped beyond it.
  private static let maxWidth: CGFloat = 900
  private static var edge = AlertLayout.Edge.top
  private static var keyMonitor: Any?
  private static var locatingCaret = false

  private let panel: NSPanel
  private let label: NSTextField
  private let screen: NSScreen?
  private let untilTyping: Bool
  private var closed = false

  /// Called once, when the alert closes, early or not.
  var onClose: (() -> Void)?

  private init(_ message: String, screen: NSScreen?, untilTyping: Bool) {
    self.screen = screen
    self.untilTyping = untilTyping
    label = NSTextField(labelWithString: message)
    label.font = Self.font
    label.textColor = .white
    label.alignment = .center
    label.maximumNumberOfLines = 0
    label.preferredMaxLayoutWidth = Self.maxWidth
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

  /// Shows `message` for `seconds` on `screen` (the main screen when nil), closing it earlier once a key is typed when
  /// `untilTyping`, and returns the alert, to close it earlier.
  @discardableResult
  static func show(
    _ message: String, seconds: TimeInterval = 2, on screen: NSScreen? = nil, untilTyping: Bool = false
  ) -> Alert {
    let alert = Alert(message, screen: screen, untilTyping: untilTyping)
    shown.append(alert)
    watchTyping()
    layout()
    alert.panel.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak alert] in
      alert?.close()
    }
    return alert
  }

  /// Returns the lines `text` takes once wrapped in an alert, e.g. to cut a long message to a few.
  static func lines(of text: String) -> Int {
    let bounds = (text as NSString).boundingRect(
      with: NSSize(width: maxWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    let layout = NSLayoutManager()
    return max(1, Int((bounds.height / layout.defaultLineHeight(for: font)).rounded()))
  }

  /// Replaces its message, resizing it, e.g. a live transcript.
  func update(_ message: String) {
    guard !closed, label.stringValue != message else {
      return
    }
    label.stringValue = message
    let size = label.fittingSize
    let frame = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height + 24)
    panel.setContentSize(frame.size)
    panel.contentView?.frame = frame
    label.frame = NSRect(x: 20, y: 12, width: size.width, height: size.height)
    Alert.layout()
  }

  /// Closes the alert.
  func close() {
    guard !closed else {
      return
    }
    closed = true
    panel.orderOut(nil)
    Alert.shown.removeAll { $0 === self }
    if Alert.shown.isEmpty {
      Alert.stopWatchingTyping()
    }
    Alert.layout()
    onClose?()
    onClose = nil
  }

  private static func watchTyping() {
    guard keyMonitor == nil else {
      return
    }
    keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
      if event.modifierFlags.intersection([.command, .control]).isEmpty {
        for alert in shown where alert.untilTyping {
          alert.close()
        }
        moveAwayFromCaret()
      }
    }
  }

  private static func stopWatchingTyping() {
    if let keyMonitor {
      NSEvent.removeMonitor(keyMonitor)
    }
    keyMonitor = nil
    edge = .top
  }

  private static func moveAwayFromCaret() {
    guard edge == .top, !locatingCaret, !shown.isEmpty else {
      return
    }
    locatingCaret = true
    Caret.point { point in
      locatingCaret = false
      guard let screen = layoutScreen, !shown.isEmpty else {
        return
      }
      edge = AlertLayout.edge(awayFromCaretY: point?.y, frame: screen.frame)
      layout()
    }
  }

  /// The screen of the latest alert asking for one, else the main screen.
  private static var layoutScreen: NSScreen? {
    return shown.last(where: { $0.screen != nil })?.screen ?? NSScreen.main
  }

  private static func layout() {
    guard let screen = layoutScreen else {
      return
    }
    let sizes = shown.map(\.panel.frame.size)
    let origins =
      switch edge {
      case .top:
        AlertLayout.origins(
          sizes: sizes, frame: screen.frame, visibleTop: screen.visibleFrame.maxY, safeTop: screen.safeAreaInsets.top,
          gap: 8)
      case .bottom:
        AlertLayout.bottomOrigins(sizes: sizes, frame: screen.frame, visibleBottom: screen.visibleFrame.minY, gap: 8)
      }
    for (alert, origin) in zip(shown, origins) {
      alert.panel.setFrameOrigin(origin)
    }
  }
}
