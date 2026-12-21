import AppKit

/// A question shown in a `Dialog`: its first line in bold, details under it, and buttons.
package struct DialogRequest {
  var title: String
  var message: String?
  var buttons: [String]
  /// The button Return presses.
  var defaultButton: Int
  /// The button Esc presses, nil for none: Esc then answers nil.
  var cancelButton: Int?
  /// Called with the index of the button pressed, nil when closed otherwise.
  var onChoose: (Int?) -> Void

  package init(
    title: String,
    message: String? = nil,
    buttons: [String],
    defaultButton: Int,
    cancelButton: Int? = nil,
    onChoose: @escaping (Int?) -> Void
  ) {
    self.title = title
    self.message = message
    self.buttons = buttons
    self.defaultButton = defaultButton
    self.cancelButton = cancelButton
    self.onChoose = onChoose
  }
}

/// Panel that takes the keyboard without activating the helper, like the picker's.
private final class DialogPanel: NSPanel {
  var onKey: ((NSEvent) -> Bool)?

  override var canBecomeKey: Bool { true }

  override func keyDown(with event: NSEvent) {
    if let onKey, onKey(event) {
      return
    }
    super.keyDown(with: event)
  }
}

/// A question with buttons, for the confirmations that need more than a line, centered on the main screen.
package final class Dialog: NSObject, NSWindowDelegate {
  package static let shared = Dialog()

  private let panel: DialogPanel
  private var request: DialogRequest?

  private override init() {
    panel = DialogPanel(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 160),
      styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
    super.init()
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    panel.isMovableByWindowBackground = true
    panel.level = .modalPanel
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.delegate = self
    for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      panel.standardWindowButton(button)?.isHidden = true
    }
    panel.onKey = { [weak self] event in self?.handle(event) ?? false }
  }

  /// Shows `request`, replacing the request shown, which answers nil.
  package func show(_ request: DialogRequest) {
    finish(nil)
    self.request = request
    panel.contentView = content(of: request)
    panel.setContentSize(panel.contentView?.fittingSize ?? NSSize(width: 520, height: 160))
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    let buttons = panel.contentView.map(Self.buttons(in:)) ?? []
    panel.makeFirstResponder(buttons.first { $0.tag == request.defaultButton })
  }

  private static func buttons(in view: NSView) -> [NSButton] {
    return view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
  }

  private func content(of request: DialogRequest) -> NSView {
    let title = NSTextField(wrappingLabelWithString: request.title)
    title.font = .boldSystemFont(ofSize: 15)
    let stack = NSStackView(views: [title])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.edgeInsets = NSEdgeInsets(top: 28, left: 22, bottom: 18, right: 22)
    if let message = request.message, !message.isEmpty {
      let details = NSTextField(wrappingLabelWithString: message)
      details.font = .systemFont(ofSize: 13)
      details.textColor = .secondaryLabelColor
      stack.addArrangedSubview(details)
    }
    let buttons = NSStackView(
      views: request.buttons.enumerated().map { index, label in
        let button = NSButton(title: label, target: self, action: #selector(pressed(_:)))
        button.tag = index
        button.bezelStyle = .rounded
        if index == request.defaultButton {
          button.keyEquivalent = "\r"
        }
        return button
      })
    buttons.orientation = .horizontal
    buttons.spacing = 8
    let row = NSStackView(views: [NSView(), buttons])
    row.orientation = .horizontal
    stack.addArrangedSubview(row)
    for view in [title, stack.arrangedSubviews.count > 2 ? stack.arrangedSubviews[1] : nil, row].compactMap({ $0 }) {
      view.widthAnchor.constraint(equalToConstant: 476).isActive = true
    }
    return stack
  }

  @objc private func pressed(_ sender: NSButton) {
    finish(sender.tag)
  }

  /// Presses the default button on Return and the cancel one on Esc.
  private func handle(_ event: NSEvent) -> Bool {
    guard let request else {
      return false
    }
    switch event.keyCode {
    case 36, 76:
      finish(request.defaultButton)
    case 53:
      finish(request.cancelButton)
    default:
      return false
    }
    return true
  }

  private func finish(_ button: Int?) {
    guard let request else {
      return
    }
    self.request = nil
    panel.orderOut(nil)
    request.onChoose(button)
  }
}
