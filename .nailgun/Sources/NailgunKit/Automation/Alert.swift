import AppKit
import NailgunCore

/// Short messages in a rounded box centered on the main screen (or the one asked for), stacked when several are
/// shown: where `settings` says for the frontmost app, by default on the half of the screen the text cursor is not in,
/// at the bottom just above the Dock when the app does not tell where it is. Typing while they show closes those shown
/// until typing, and moves the others away from the cursor again.
package final class Alert {
  private static var shown: [Alert] = []
  private static let font = NSFont.systemFont(ofSize: 20)
  /// Width of the text, wrapped beyond it.
  private static let maxWidth: CGFloat = 900
  /// Where alerts show, the `alerts` settings of nailgun.yaml.
  package static var settings = AlertSettings()
  private static var edge = AlertLayout.Edge.bottom
  private static var placement = AlertPlacement.caret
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
    label.attributedStringValue = Self.attributed(message)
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
  package static func show(
    _ message: String, seconds: TimeInterval = 2, on screen: NSScreen? = nil, untilTyping: Bool = false
  ) -> Alert {
    let alert = Alert(message, screen: screen, untilTyping: untilTyping)
    let first = shown.isEmpty
    shown.append(alert)
    watchTyping()
    if first {
      place()
    }
    layout()
    alert.panel.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak alert] in
      alert?.close()
    }
    return alert
  }

  /// Replaces its message, resizing it, e.g. a live transcript.
  func update(_ message: String) {
    guard !closed, label.stringValue != message else {
      return
    }
    label.attributedStringValue = Self.attributed(message)
    let size = label.fittingSize
    let frame = NSRect(x: 0, y: 0, width: size.width + 40, height: size.height + 24)
    panel.setContentSize(frame.size)
    panel.contentView?.frame = frame
    label.frame = NSRect(x: 20, y: 12, width: size.width, height: size.height)
    Alert.layout()
  }

  /// Returns `message` centered, or as a table when its lines hold tabs (`key\tdescription`): those lines left-aligned
  /// in two columns, the others centered.
  private static func attributed(_ message: String) -> NSAttributedString {
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
    let lines = message.components(separatedBy: "\n")
    let keyWidth =
      lines.compactMap { line in
        line.firstIndex(of: "\t").map { (String(line[..<$0]) as NSString).size(withAttributes: attributes).width }
      }.max()
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    guard let keyWidth else {
      return NSAttributedString(string: message, attributes: attributes.merging([.paragraphStyle: centered]) { $1 })
    }
    let table = NSMutableParagraphStyle()
    table.alignment = .left
    table.tabStops = [NSTextTab(textAlignment: .left, location: keyWidth + 24)]
    table.headIndent = keyWidth + 24
    let result = NSMutableAttributedString()
    for (index, line) in lines.enumerated() {
      let style = line.contains("\t") ? table : centered
      let text = line + (index < lines.count - 1 ? "\n" : "")
      result.append(NSAttributedString(string: text, attributes: attributes.merging([.paragraphStyle: style]) { $1 }))
    }
    return result
  }

  /// Closes the alert.
  package func close() {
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
  }

  /// Picks the placement of the frontmost app for the alerts about to show, then the edge away from its text cursor
  /// once Accessibility tells where it is.
  private static func place() {
    let app = NSWorkspace.shared.frontmostApplication
    placement = settings.placement(bundleID: app?.bundleIdentifier, name: app?.localizedName)
    edge = placement.edge(caretY: nil, frame: layoutScreen?.frame ?? .zero)
    moveAwayFromCaret()
  }

  private static func moveAwayFromCaret() {
    guard placement == .caret, !locatingCaret, !shown.isEmpty else {
      return
    }
    locatingCaret = true
    Caret.point { point in
      locatingCaret = false
      guard let screen = layoutScreen, !shown.isEmpty else {
        return
      }
      let away = placement.edge(caretY: point?.y, frame: screen.frame)
      guard away != edge else {
        return
      }
      edge = away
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
