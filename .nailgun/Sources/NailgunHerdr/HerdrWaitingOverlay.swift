import AppKit
import NailgunCore
import NailgunKit

/// Shows the Herdr agents that need the user: a small toast in the top right corner while the user works, once per
/// agent, and a screen-wide overlay once nothing was typed or clicked for `threshold` seconds. Neither takes the focus
/// nor the clicks. The toast closes as soon as the mouse moves (after `HerdrWaiting.Display.grace`), the overlay on any
/// input, and both once no agent waits. Neither shows while the user picks or dictates (`PromptMarker.isBusy`), a
/// shown one closing then. Checks every few seconds; `hc ls` runs on a background queue.
final class HerdrWaitingOverlay {
  /// Seconds between checks.
  private static let interval: TimeInterval = 5
  /// What closes the toast: moving the mouse.
  private static let toastCloseEvents: NSEvent.EventTypeMask = [
    .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
  ]
  /// What closes the screen-wide overlay: any input.
  private static let screenCloseEvents: NSEvent.EventTypeMask = toastCloseEvents.union([
    .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
  ])

  private let client: HerdrClient
  /// Seconds without input before the overlay shows, `herdrWaitingAlertSeconds`.
  var threshold: Double
  private let log: (String) -> Void
  /// Seconds the screen-wide overlay stays untouched before `onUnattended`, 0 for never.
  var unattendedAfter: Double = 30
  /// Called with the blocked terminals on each check once the screen-wide overlay was left alone for
  /// `unattendedAfter`: the user is away, e.g. to push them to the phone.
  var onUnattended: ((Set<String>) -> Void)?
  private var timer: Timer?
  private var panel: NSPanel?
  private var display: HerdrWaiting.Display?
  private var shownAt = Date.distantPast
  private var monitor: Any?
  /// The waiting agents already in a toast or the overlay, not toasted again while they wait.
  private var shownAgents: Set<String> = []
  private var checking = false

  /// `log` receives why the screen-wide overlay shows.
  init(client: HerdrClient, threshold: Double, log: @escaping (String) -> Void) {
    self.client = client
    self.threshold = threshold
    self.log = log
  }

  /// Starts checking, unless `threshold` is not positive.
  func start() {
    guard threshold > 0 else {
      return
    }
    timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in self?.check() }
  }

  /// Seconds since the last key press, click or mouse move of the session (`session`) and of the hardware
  /// (`hardware`): the session misses the hardware input sent to another Mac (Universal Control), the hardware the
  /// input coming from one, so the shorter one counts.
  private static func idleSeconds() -> (session: Double, hardware: Double) {
    // swift-format-ignore: NeverForceUnwrap
    let anyInput = CGEventType(rawValue: ~0)!
    return (
      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput),
      CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
    )
  }

  private func check() {
    guard !checking else {
      return
    }
    checking = true
    DispatchQueue.global(qos: .utility).async { [weak self, client] in
      let terminals = client.hcTerminals() ?? []
      let waiting = HerdrWaiting.lines(terminals)
      let blocked = HerdrWaiting.blocked(terminals)
      DispatchQueue.main.async {
        self?.checking = false
        self?.update(waiting)
        self?.notifyUnattended(blocked)
      }
    }
  }

  private func update(_ waiting: [String]) {
    shownAgents.formIntersection(waiting)
    let busy = PromptMarker.isBusy
    if waiting.isEmpty || busy {
      close()
      return
    }
    guard display != .screen else {
      return
    }
    let idle = Self.idleSeconds()
    let next = HerdrWaiting.display(
      waiting: waiting, shown: shownAgents, idleSeconds: min(idle.session, idle.hardware), threshold: threshold,
      busy: busy)
    guard let next, next != display else {
      return
    }
    if next == .screen {
      log(
        "Agents waiting after \(Int(idle.session))s without session input, \(Int(idle.hardware))s without "
          + "hardware input: \(waiting.joined(separator: ", "))")
    }
    close()
    show(next, waiting: waiting)
  }

  private func notifyUnattended(_ blocked: Set<String>) {
    guard display == .screen, unattendedAfter > 0, Date().timeIntervalSince(shownAt) >= unattendedAfter,
      !blocked.isEmpty
    else {
      return
    }
    onUnattended?(blocked)
  }

  private func show(_ display: HerdrWaiting.Display, waiting: [String]) {
    guard let screen = NSScreen.main else {
      return
    }
    let panel =
      switch display {
      case .toast: Self.toast(waiting, on: screen)
      case .screen: Self.screen(waiting, on: screen)
      }
    panel.orderFrontRegardless()
    self.panel = panel
    self.display = display
    shownAt = Date()
    shownAgents.formUnion(waiting)
    let events = display == .toast ? Self.toastCloseEvents : Self.screenCloseEvents
    monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in self?.input() }
  }

  private func input() {
    guard let display, display.closes(shownFor: Date().timeIntervalSince(shownAt)) else {
      return
    }
    close()
  }

  private func close() {
    if let monitor {
      NSEvent.removeMonitor(monitor)
    }
    monitor = nil
    panel?.orderOut(nil)
    panel = nil
    display = nil
  }

  private static func title(_ waiting: [String]) -> String {
    return waiting.count == 1 ? "🤖 An agent needs you" : "🤖 \(waiting.count) agents need you"
  }

  private static func panel(frame: NSRect, level: NSWindow.Level) -> NSPanel {
    let panel = NSPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = level
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    return panel
  }

  /// A small box in the top right corner of `screen`, under the menu bar.
  private static func toast(_ waiting: [String], on screen: NSScreen) -> NSPanel {
    let title = label(title(waiting), size: 16, weight: .bold, alignment: .left)
    let list = label(waiting.joined(separator: "\n"), size: 13, weight: .regular, alignment: .left)
    for label in [title, list] {
      label.preferredMaxLayoutWidth = 420
    }
    let stack = NSStackView(views: [title, list])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 4
    stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    let size = stack.fittingSize
    let margin: CGFloat = 12
    let visible = screen.visibleFrame
    let frame = NSRect(
      x: visible.maxX - size.width - margin, y: visible.maxY - size.height - margin, width: size.width,
      height: size.height)
    let panel = panel(frame: frame, level: .statusBar)
    let box = NSView(frame: NSRect(origin: .zero, size: size))
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.85).cgColor
    box.layer?.cornerRadius = 10
    stack.frame = box.bounds
    box.addSubview(stack)
    panel.contentView = box
    return panel
  }

  /// A red overlay over the whole of `screen`.
  private static func screen(_ waiting: [String], on screen: NSScreen) -> NSPanel {
    let frame = screen.frame
    let panel = panel(frame: frame, level: .screenSaver)
    let box = NSView(frame: NSRect(origin: .zero, size: frame.size))
    box.wantsLayer = true
    box.layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.55).cgColor
    let title = label(title(waiting), size: 120, weight: .bold, alignment: .center)
    let list = label(waiting.joined(separator: "\n"), size: 48, weight: .medium, alignment: .center)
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
    return panel
  }

  private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight, alignment: NSTextAlignment)
    -> NSTextField
  {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = .white
    label.alignment = alignment
    return label
  }
}
