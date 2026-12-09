import AppKit
import MinigunCore
import NailgunCore

/// Focus follows the mouse in Herdr, like iTerm2's: while Herdr is frontmost, the pane under the pointer is focused
/// once the pointer rests there with no button down. Herdr does not tell where its panes are, so they are guessed by
/// `HerdrPaneGeometry`; `showGeometry` draws the guess to check it.
final class HerdrFollowMouse {
  private static let herdrSettingsFile = Paths.expand("~/.config/herdr-app/settings.json")
  private static let outlineSeconds: TimeInterval = 3

  private let client: HerdrClient
  private let log: (String, String) -> Void
  private let queue = DispatchQueue(label: "nailgun.herdr.follow-mouse")
  private var settings = HerdrSettings.FollowMouse()
  private var active = false
  private var monitor: Any?
  private var rest: DispatchWorkItem?
  private var outlines: [NSWindow] = []

  init(client: HerdrClient, log: @escaping (String, String) -> Void) {
    self.client = client
    self.log = log
  }

  /// Applies `settings`, following the mouse while Herdr is `active` and it is enabled.
  func update(settings: HerdrSettings.FollowMouse, active: Bool) {
    self.settings = settings
    self.active = active
    let on = active && settings.enabled
    if on, monitor == nil {
      monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.moved() }
    } else if !on, let installed = monitor {
      NSEvent.removeMonitor(installed)
      monitor = nil
      rest?.cancel()
    }
  }

  private func moved() {
    rest?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.rested() }
    rest = work
    DispatchQueue.main.asyncAfter(deadline: .now() + settings.delaySeconds, execute: work)
  }

  private func rested() {
    guard active, NSEvent.pressedMouseButtons == 0, let pid = herdrPid() else {
      return
    }
    let point = CGEvent(source: nil)?.location ?? .zero
    let settings = self.settings
    queue.async { [weak self] in
      guard let self, let found = self.geometry(pid: pid, settings: settings),
        let pane = HerdrPaneGeometry.pane(at: point, in: found.rects), pane != found.focused
      else {
        return
      }
      self.client.doCommand("pane.focus", arguments: ["pane": pane])
    }
  }

  /// Draws where the panes of the shown tab are guessed to be, for a few seconds.
  func showGeometry() {
    guard let pid = herdrPid() else {
      Alert.show("Herdr is not running")
      return
    }
    let settings = self.settings
    queue.async { [weak self] in
      let found = self?.geometry(pid: pid, settings: settings)
      DispatchQueue.main.async {
        guard let self, let found else {
          Alert.show("Could not guess where the Herdr panes are, see the logs")
          return
        }
        self.log("Herdr panes guessed at \(found.rects), focused \(found.focused ?? "none")", "info")
        self.outline(found.rects, focused: found.focused)
      }
    }
  }

  private func herdrPid() -> pid_t? {
    return NSWorkspace.shared.runningApplications.first { $0.localizedName == HerdrModule.appName }?.processIdentifier
  }

  /// Returns the guessed rect of each pane of the shown tab and the focused pane, nil and logged when it cannot be
  /// guessed. Blocks on Herdr's sockets.
  private func geometry(pid: pid_t, settings: HerdrSettings.FollowMouse) -> (
    rects: [String: CGRect], focused: String?
  )? {
    guard let window = Self.window(of: pid) else {
      log("No on-screen Herdr window", "warning")
      return nil
    }
    guard let layout = client.layout(), let terminals = client.coreTerminals() else {
      return nil
    }
    let sizes = Dictionary(terminals.map { ($0.address, $0.details) }, uniquingKeysWith: { first, _ in first })
    let tab = layout.spaces.first { $0.active }?.tabs.first { $0.active }
    let panes = (tab?.terminals ?? []).compactMap { terminal -> HerdrPaneSize? in
      guard let pane = terminal.pane, let cols = sizes[terminal.terminal]?.cols,
        let rows = sizes[terminal.terminal]?.rows
      else {
        return nil
      }
      return HerdrPaneSize(pane: pane, cols: cols, rows: rows)
    }
    let anchor = CGPoint(
      x: window.maxX - (settings.inset.first ?? 0), y: window.maxY - (settings.inset.dropFirst().first ?? 0))
    guard
      let rects = HerdrPaneGeometry.rects(
        of: panes, metrics: Self.metrics(settings), window: window, anchor: anchor)
    else {
      log("No split of the Herdr panes \(panes) fits the window \(window)", "warning")
      return nil
    }
    return (rects, client.status()?.focusedPane)
  }

  /// The frame of the largest on-screen window of `pid`, in global coordinates with the origin at the top left.
  private static func window(of pid: pid_t) -> CGRect? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    let frames = (windows as? [[String: Any]] ?? []).compactMap { info -> CGRect? in
      guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0,
        let bounds = info[kCGWindowBounds as String] as? NSDictionary
      else {
        return nil
      }
      return CGRect(dictionaryRepresentation: bounds)
    }
    return frames.max { $0.width * $0.height < $1.width * $1.height }
  }

  /// The cell metrics of `settings`, the cell size measured from Herdr's font settings when not set.
  private static func metrics(_ settings: HerdrSettings.FollowMouse) -> HerdrCellMetrics {
    let herdr =
      FileManager.default.contents(atPath: herdrSettingsFile)
      .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    let zoom = herdr["zoom"] as? Double ?? 1
    let size = (herdr["font_size"] as? Double ?? 12) * zoom
    let font =
      NSFont(name: herdr["font"] as? String ?? "Menlo", size: size)
      ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    let measured = NSAttributedString(string: "M", attributes: [.font: font]).size().width
    let line = (font.ascender - font.descender + font.leading).rounded(.up)
    return HerdrCellMetrics(
      cellWidth: settings.cellWidth ?? measured * (herdr["terminal_cell_width"] as? Double ?? 1),
      cellHeight: settings.cellHeight ?? line * (herdr["terminal_line_height"] as? Double ?? 1),
      paddingX: (settings.padding.first ?? 0) * zoom, paddingY: (settings.padding.dropFirst().first ?? 0) * zoom,
      gap: settings.gap)
  }

  /// Draws a border around each of `rects`, the focused pane's in another color, for a few seconds.
  private func outline(_ rects: [String: CGRect], focused: String?) {
    clearOutlines()
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    outlines = rects.map { pane, rect in
      let frame = NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
      let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isOpaque = false
      window.backgroundColor = .clear
      window.ignoresMouseEvents = true
      window.level = .floating
      let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
      view.wantsLayer = true
      view.layer?.borderWidth = 3
      view.layer?.borderColor = (pane == focused ? NSColor.systemGreen : NSColor.systemOrange).cgColor
      window.contentView = view
      window.orderFrontRegardless()
      return window
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.outlineSeconds) { [weak self] in
      self?.clearOutlines()
    }
  }

  private func clearOutlines() {
    for window in outlines {
      window.orderOut(nil)
    }
    outlines = []
  }
}
