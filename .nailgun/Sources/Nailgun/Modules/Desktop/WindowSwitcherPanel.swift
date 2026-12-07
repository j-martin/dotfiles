import AppKit
import NailgunCore
import ScreenCaptureKit

/// The ⌘Tab switcher's overlays, laid out like the XrossMediaBar: a dimmed backdrop over the screen, the app row as a
/// horizontal band with the selected app at a fixed spot, and the selected app's windows as their own overlay, a
/// column crossing the row at that app, the selected window just below the row, the ones passed above it. None takes
/// the keyboard: the event tap does.
final class WindowSwitcherPanel {
  /// Where the selected app sits, as a fraction of the screen's width and height from its bottom left.
  private static let anchor = CGPoint(x: 0.3, y: 0.62)
  private static let iconSize: CGFloat = 84
  private static let iconSpacing: CGFloat = 128
  private static let rowHeight: CGFloat = 150
  private static let selectedThumbnail = CGSize(width: 224, height: 140)
  private static let thumbnail = CGSize(width: 128, height: 80)
  private static let gap: CGFloat = 16

  private let backdrop = WindowSwitcherPanel.overlay()
  private let row = WindowSwitcherPanel.overlay()
  private let column = WindowSwitcherPanel.overlay()

  init() {
    let blur = NSVisualEffectView()
    blur.material = .fullScreenUI
    blur.state = .active
    blur.blendingMode = .behindWindow
    let dim = NSView()
    dim.wantsLayer = true
    dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
    dim.autoresizingMask = [.width, .height]
    blur.addSubview(dim)
    backdrop.contentView = blur
  }

  /// Shows `state` on the screen under the pointer, with the thumbnails `thumbnail` has.
  func show(_ state: WindowSwitcherState, thumbnail: (UInt32) -> NSImage?) {
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    guard let screen else {
      return
    }
    let visible = screen.visibleFrame
    let anchor = CGPoint(
      x: visible.minX + visible.width * Self.anchor.x, y: visible.minY + visible.height * Self.anchor.y)
    backdrop.setFrame(screen.frame, display: true)
    backdrop.contentView?.subviews.first?.frame = NSRect(origin: .zero, size: screen.frame.size)
    showRow(state, anchor: anchor, visible: visible)
    showColumn(state, anchor: anchor, visible: visible, thumbnail: thumbnail)
    backdrop.orderFrontRegardless()
    row.orderFrontRegardless()
    column.orderFrontRegardless()
  }

  /// Hides the overlays.
  func hide() {
    for panel in [column, row, backdrop] {
      panel.orderOut(nil)
    }
  }

  private func showRow(_ state: WindowSwitcherState, anchor: CGPoint, visible: CGRect) {
    let frame = NSRect(x: visible.minX, y: anchor.y - Self.rowHeight / 2, width: visible.width, height: Self.rowHeight)
    row.setFrame(frame, display: false)
    let content = Self.clear(row)
    let centerX = anchor.x - frame.minX
    for (index, app) in state.visibleApps.enumerated() {
      let selected = index == state.appIndex
      let size = selected ? Self.iconSize : Self.iconSize * 0.72
      let x = centerX + CGFloat(index - state.appIndex) * Self.iconSpacing
      guard x > -size, x < frame.width + size else {
        continue
      }
      let icon = NSImageView(
        frame: NSRect(x: x - size / 2, y: Self.rowHeight / 2 - size / 2 + 10, width: size, height: size))
      icon.image = NSRunningApplication(processIdentifier: app.pid)?.icon
      icon.imageScaling = .scaleProportionallyUpOrDown
      icon.alphaValue = selected ? 1 : 0.55
      content.addSubview(icon)
    }
    let name = Self.label(
      state.selectedApp?.name ?? "No match", size: 15, weight: .semibold,
      frame: NSRect(x: centerX - 150, y: 4, width: 300, height: 20))
    name.alignment = .center
    content.addSubview(name)
    if !state.query.isEmpty {
      content.addSubview(
        Self.label(
          "⌕ " + state.query, size: 22, weight: .light,
          frame: NSRect(x: centerX + Self.iconSize, y: Self.rowHeight - 34, width: 600, height: 28)))
    }
  }

  private func showColumn(
    _ state: WindowSwitcherState, anchor: CGPoint, visible: CGRect, thumbnail: (UInt32) -> NSImage?
  ) {
    let left = anchor.x - Self.selectedThumbnail.width / 2
    let frame = NSRect(x: left, y: visible.minY, width: visible.maxX - left - 40, height: visible.height)
    column.setFrame(frame, display: false)
    let content = Self.clear(column)
    let windows = state.selectedApp?.windows ?? []
    let fallback = state.selectedApp.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.icon }
    let rowTop = anchor.y - frame.minY + Self.rowHeight / 2
    let rowBottom = anchor.y - frame.minY - Self.rowHeight / 2
    let step = Self.thumbnail.height + Self.gap
    let split = SwitcherColumn(
      count: windows.count, selected: state.windowIndex,
      aboveLimit: Int((frame.height - rowTop) / step),
      belowLimit: Int((rowBottom - Self.selectedThumbnail.height) / step) + 1)
    let centerX = Self.selectedThumbnail.width / 2

    var y = rowTop + Self.gap
    for index in split.above {
      addWindow(
        windows[index], selected: false, centerX: centerX, y: y, in: content, thumbnail: thumbnail, fallback: fallback)
      y += step
    }
    y = rowBottom - Self.gap
    for index in split.below {
      let selected = index == state.windowIndex
      let size = selected ? Self.selectedThumbnail : Self.thumbnail
      y -= size.height
      addWindow(
        windows[index], selected: selected, centerX: centerX, y: y, in: content, thumbnail: thumbnail,
        fallback: fallback)
      y -= Self.gap
    }
    let hidden = windows.count - split.above.count - split.below.count
    if hidden > 0 {
      content.addSubview(
        Self.label(
          "+\(hidden) more", size: 12, weight: .regular,
          frame: NSRect(x: centerX - 60, y: max(y - 18, 4), width: 120, height: 16)))
    }
  }

  private func addWindow(
    _ window: SwitcherWindow, selected: Bool, centerX: CGFloat, y: CGFloat, in content: NSView,
    thumbnail: (UInt32) -> NSImage?, fallback: NSImage?
  ) {
    let size = selected ? Self.selectedThumbnail : Self.thumbnail
    let image = NSImageView(frame: NSRect(x: centerX - size.width / 2, y: y, width: size.width, height: size.height))
    image.image = thumbnail(window.id) ?? fallback
    image.imageScaling = .scaleProportionallyUpOrDown
    image.wantsLayer = true
    image.layer?.cornerRadius = 6
    image.layer?.masksToBounds = true
    image.alphaValue = selected ? 1 : (window.isMinimized ? 0.35 : 0.6)
    content.addSubview(image)
    let title = window.title.isEmpty ? "Untitled" : window.title
    let label = Self.label(
      title + (window.isMinimized ? "  (minimized)" : ""), size: selected ? 20 : 14,
      weight: selected ? .medium : .regular,
      frame: NSRect(
        x: centerX + size.width / 2 + 18, y: y + size.height / 2 - 12,
        width: content.bounds.width - centerX - size.width / 2 - 30, height: 26))
    label.alphaValue = selected ? 1 : 0.65
    content.addSubview(label)
  }

  private static func overlay() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = .popUpMenu
    panel.hasShadow = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.contentView = NSView()
    return panel
  }

  /// Empties the content of `panel`, sized to it, and returns it.
  private static func clear(_ panel: NSPanel) -> NSView {
    let content = panel.contentView ?? NSView()
    for view in content.subviews {
      view.removeFromSuperview()
    }
    content.frame = NSRect(origin: .zero, size: panel.frame.size)
    return content
  }

  private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight, frame: NSRect) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = .white
    label.lineBreakMode = .byTruncatingTail
    label.frame = frame
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.8)
    shadow.shadowBlurRadius = 4
    label.shadow = shadow
    return label
  }
}

/// Thumbnails of windows, captured with ScreenCaptureKit, which needs the Screen Recording permission; each opening
/// of the switcher captures them again, the last capture showing until then, e.g. for a hidden app's windows.
final class WindowThumbnails {
  private static let width = 320
  private var images: [UInt32: NSImage] = [:]
  private var requested: Set<UInt32> = []
  private var askedPermission = false

  /// Forgets which windows were captured, so the next `load` captures them again.
  func reset() {
    requested = []
  }

  /// Drops the thumbnails of the windows not in `ids`, e.g. closed ones.
  func keep(_ ids: Set<UInt32>) {
    images = images.filter { ids.contains($0.key) }
  }

  /// Returns the last thumbnail of the window `id`.
  func image(of id: UInt32) -> NSImage? {
    return images[id]
  }

  /// Captures the windows of `ids` not captured since `reset`, calling `loaded` on the main queue after each.
  func load(_ ids: [UInt32], loaded: @escaping () -> Void) {
    let missing = ids.filter { !requested.contains($0) }
    guard !missing.isEmpty, hasPermission() else {
      return
    }
    requested.formUnion(missing)
    Task.detached {
      guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else {
        return
      }
      for id in missing {
        guard let window = content.windows.first(where: { $0.windowID == id }), window.frame.width > 0 else {
          continue
        }
        let configuration = SCStreamConfiguration()
        configuration.width = Self.width
        configuration.height = Int(CGFloat(Self.width) * window.frame.height / window.frame.width)
        configuration.showsCursor = false
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard
          let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        else {
          continue
        }
        DispatchQueue.main.async { [weak self] in
          self?.images[id] = NSImage(cgImage: image, size: .zero)
          loaded()
        }
      }
    }
  }

  private func hasPermission() -> Bool {
    if CGPreflightScreenCaptureAccess() {
      return true
    }
    if !askedPermission {
      askedPermission = true
      Output.log(
        "The ⌘Tab thumbnails need the Screen Recording permission", level: "warning", logger: "windowSwitcher")
      CGRequestScreenCaptureAccess()
    }
    return false
  }
}
