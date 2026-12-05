import AppKit
import NailgunCore

/// A screen-wide overlay listing the Herdr agents that need the user, shown once nothing was typed or clicked for
/// `threshold` seconds while one waits, and closed as soon as the user is back. Checks every few seconds; `hc ls`
/// runs on a background queue.
final class HerdrWaitingOverlay {
  /// Seconds between checks.
  private static let interval: TimeInterval = 5
  /// Idle seconds under which the user is back, closing the overlay.
  private static let backSeconds: Double = 2

  private let client: HerdrClient
  private let threshold: Double
  private var timer: Timer?
  private var panel: NSPanel?
  private var checking = false

  init(client: HerdrClient, threshold: Double) {
    self.client = client
    self.threshold = threshold
  }

  /// Starts checking, unless `threshold` is not positive.
  func start() {
    guard threshold > 0 else {
      return
    }
    timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in self?.check() }
  }

  /// Seconds since the last key press, click or mouse move.
  private static func idleSeconds() -> Double {
    // swift-format-ignore: NeverForceUnwrap
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
  }

  private func check() {
    let idle = Self.idleSeconds()
    if panel != nil {
      if idle < Self.backSeconds {
        close()
      }
      return
    }
    guard idle >= threshold, !checking else {
      return
    }
    checking = true
    DispatchQueue.global(qos: .utility).async { [weak self, client] in
      let waiting = HerdrWaiting.lines(client.hcTerminals() ?? [])
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        self.checking = false
        if HerdrWaiting.shows(waiting: waiting, idleSeconds: Self.idleSeconds(), threshold: self.threshold) {
          self.show(waiting)
        }
      }
    }
  }

  private func show(_ waiting: [String]) {
    guard let screen = NSScreen.main else {
      return
    }
    let frame = screen.frame
    let panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let box = NSView(frame: NSRect(origin: .zero, size: frame.size))
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.55).cgColor
    let title = Self.label(
      waiting.count == 1 ? "🤖 An agent needs you" : "🤖 \(waiting.count) agents need you", size: 120, weight: .bold)
    let list = Self.label(waiting.joined(separator: "\n"), size: 48, weight: .medium)
    let stack = NSStackView(views: [title, list])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 40
    stack.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: box.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: box.centerYAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualTo: box.widthAnchor, constant: -160),
    ])
    panel.contentView = box
    panel.orderFrontRegardless()
    self.panel = panel
  }

  private func close() {
    panel?.orderOut(nil)
    panel = nil
  }

  private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = .white
    label.alignment = .center
    return label
  }
}
