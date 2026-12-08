import AppKit
import NailgunCore
import ScreenCaptureKit

/// The ⌘Tab switcher's two overlays, crossing like the XrossMediaBar: the app row, horizontal and centered on the
/// screen, its apps numbered for ⌘1 to ⌘9, and the selected app's windows, a vertical column crossing the row at that
/// app, the selected window just below the row and the ones passed above it, each with when it was last switched to,
/// and the selected window's screenshot, large on the left of the screen. None takes the keyboard: the event tap does.
final class WindowSwitcherPanel {
  private static let iconSize: CGFloat = 72
  private static let iconSpacing: CGFloat = 96
  private static let padding: CGFloat = 14
  private static let nameHeight: CGFloat = 22
  private static let queryHeight: CGFloat = 30
  private static let selectedThumbnail = CGSize(width: 200, height: 125)
  private static let thumbnail = CGSize(width: 120, height: 75)
  private static let gap: CGFloat = 12
  private static let columnWidth: CGFloat = 560
  private static let margin: CGFloat = 24

  private let row = WindowSwitcherPanel.overlay()
  private let column = WindowSwitcherPanel.overlay()
  private let large = WindowSwitcherPanel.overlay()

  /// Shows `state` on the screen under the pointer, with the thumbnails `thumbnail` has and the selected window's
  /// `screenshot`.
  func show(_ state: WindowSwitcherState, thumbnail: (UInt32) -> NSImage?, screenshot: NSImage?) {
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    guard let screen else {
      return
    }
    let visible = screen.visibleFrame
    let iconX = showRow(state, visible: visible)
    showColumn(state, iconX: iconX, rowFrame: row.frame, visible: visible, thumbnail: thumbnail)
    showScreenshot(screenshot, visible: visible)
    column.orderFrontRegardless()
    row.orderFrontRegardless()
  }

  /// Hides the overlays.
  func hide() {
    large.orderOut(nil)
    column.orderOut(nil)
    row.orderOut(nil)
  }

  /// Shows `image` on the left of `visible`, up to a third of its width, centered vertically; the row and column stay
  /// above it.
  private func showScreenshot(_ image: NSImage?, visible: CGRect) {
    guard let image, image.size.width > 0, image.size.height > 0 else {
      large.orderOut(nil)
      return
    }
    let maxWidth = visible.width / 3
    let maxHeight = visible.height - 2 * Self.margin
    let scale = min(maxWidth / image.size.width, maxHeight / image.size.height)
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let frame = NSRect(
      x: visible.minX + Self.margin, y: visible.midY - size.height / 2 - Self.padding,
      width: size.width + 2 * Self.padding, height: size.height + 2 * Self.padding)
    large.setFrame(frame, display: false)
    let content = Self.clear(large)
    let view = NSImageView(frame: NSRect(x: Self.padding, y: Self.padding, width: size.width, height: size.height))
    view.image = image
    view.imageScaling = .scaleProportionallyUpOrDown
    content.addSubview(view)
    large.orderFrontRegardless()
  }

  /// Shows the app row centered in `visible`, the apps around the selected one when they do not all fit, and returns
  /// the screen x of the selected app's center.
  private func showRow(_ state: WindowSwitcherState, visible: CGRect) -> CGFloat {
    let apps = state.visibleApps
    let fitting = max(1, Int((visible.width - 80 - 2 * Self.padding) / Self.iconSpacing))
    let first = max(0, min(state.appIndex - fitting / 2, apps.count - fitting))
    let shown = Array(apps.enumerated()).dropFirst(first).prefix(fitting)
    let width = CGFloat(max(shown.count, 3)) * Self.iconSpacing + 2 * Self.padding
    let queryHeight = state.query.isEmpty ? 0 : Self.queryHeight
    let height = Self.iconSize + 2 * Self.padding + Self.nameHeight + queryHeight
    let frame = NSRect(
      x: visible.midX - width / 2, y: visible.midY - height / 2 + visible.height * 0.1, width: width, height: height)
    row.setFrame(frame, display: false)
    let content = Self.clear(row)
    let left = (width - CGFloat(shown.count) * Self.iconSpacing) / 2
    var selectedX = frame.midX
    for (offset, (index, app)) in shown.enumerated() {
      let centerX = left + (CGFloat(offset) + 0.5) * Self.iconSpacing
      let iconFrame = NSRect(
        x: centerX - Self.iconSize / 2, y: Self.padding + Self.nameHeight, width: Self.iconSize, height: Self.iconSize)
      if index == state.appIndex {
        selectedX = frame.minX + centerX
        content.addSubview(Self.highlight(iconFrame.insetBy(dx: -8, dy: -8)))
      }
      let icon = NSImageView(frame: iconFrame)
      icon.image = NSRunningApplication(processIdentifier: app.pid)?.icon
      icon.imageScaling = .scaleProportionallyUpOrDown
      content.addSubview(icon)
      if index < 9 {
        let number = Self.label(
          "\(index + 1)", size: 11, weight: .semibold,
          frame: NSRect(x: iconFrame.maxX - 10, y: iconFrame.maxY - 10, width: 16, height: 14))
        number.textColor = .secondaryLabelColor
        content.addSubview(number)
      }
    }
    let name = Self.label(
      state.selectedApp?.name ?? "No match", size: 14, weight: .medium,
      frame: NSRect(x: Self.padding, y: 8, width: width - 2 * Self.padding, height: 18))
    name.alignment = .center
    content.addSubview(name)
    if !state.query.isEmpty {
      content.addSubview(
        Self.label(
          "⌕ " + state.query, size: 18, weight: .light,
          frame: NSRect(x: Self.padding, y: height - Self.queryHeight, width: width - 2 * Self.padding, height: 24)))
    }
    return selectedX
  }

  /// Shows the selected app's windows as a column centered on `iconX`, crossing the row: the passed ones above it,
  /// the selected one and the next ones below it.
  private func showColumn(
    _ state: WindowSwitcherState, iconX: CGFloat, rowFrame: NSRect, visible: CGRect, thumbnail: (UInt32) -> NSImage?
  ) {
    let windows = state.selectedApp?.windows ?? []
    guard !windows.isEmpty else {
      column.orderOut(nil)
      return
    }
    let step = Self.thumbnail.height + Self.gap
    let split = SwitcherColumn(
      count: windows.count, selected: state.windowIndex,
      aboveLimit: Int((visible.maxY - rowFrame.maxY - Self.padding) / step),
      belowLimit: Int((rowFrame.minY - visible.minY - Self.selectedThumbnail.height - Self.padding) / step) + 1)
    let heights = split.below.map { $0 == state.windowIndex ? Self.selectedThumbnail.height : Self.thumbnail.height }
    let below = heights.reduce(0) { $0 + $1 + Self.gap } + Self.padding
    let above = split.above.isEmpty ? Self.padding : CGFloat(split.above.count) * step + Self.padding
    let x = min(
      max(iconX - Self.selectedThumbnail.width / 2 - Self.padding, visible.minX), visible.maxX - Self.columnWidth)
    let frame = NSRect(
      x: x, y: rowFrame.minY - below, width: Self.columnWidth, height: below + rowFrame.height + above)
    column.setFrame(frame, display: false)
    let content = Self.clear(column)
    let centerX = iconX - x
    let fallback = state.selectedApp.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.icon }

    var y = below + rowFrame.height + Self.gap
    for index in split.above {
      addWindow(
        windows[index], selected: false, centerX: centerX, y: y, in: content, thumbnail: thumbnail, fallback: fallback)
      y += step
    }
    y = below - Self.gap
    for index in split.below {
      let selected = index == state.windowIndex
      y -= selected ? Self.selectedThumbnail.height : Self.thumbnail.height
      addWindow(
        windows[index], selected: selected, centerX: centerX, y: y, in: content, thumbnail: thumbnail,
        fallback: fallback)
      y -= Self.gap
    }
    let hidden = windows.count - split.above.count - split.below.count
    if hidden > 0 {
      content.addSubview(
        Self.label(
          "+\(hidden) more", size: 11, weight: .regular,
          frame: NSRect(x: Self.columnWidth - 100, y: 4, width: 90, height: 14)))
    }
  }

  private func addWindow(
    _ window: SwitcherWindow, selected: Bool, centerX: CGFloat, y: CGFloat, in content: NSView,
    thumbnail: (UInt32) -> NSImage?, fallback: NSImage?
  ) {
    let size = selected ? Self.selectedThumbnail : Self.thumbnail
    let frame = NSRect(x: centerX - size.width / 2, y: y, width: size.width, height: size.height)
    if selected {
      content.addSubview(Self.highlight(frame.insetBy(dx: -6, dy: -6)))
    }
    let image = NSImageView(frame: frame)
    image.image = thumbnail(window.id) ?? fallback
    image.imageScaling = .scaleProportionallyUpOrDown
    image.alphaValue = selected ? 1 : (window.isMinimized ? 0.4 : 0.7)
    content.addSubview(image)
    let titleX = centerX + Self.selectedThumbnail.width / 2 + 12
    let width = content.bounds.width - titleX - Self.padding
    let label = Self.label(
      window.title.isEmpty ? "Untitled" : window.title, size: selected ? 16 : 13,
      weight: selected ? .medium : .regular, frame: NSRect(x: titleX, y: y + size.height / 2, width: width, height: 22))
    label.textColor = selected ? .labelColor : .secondaryLabelColor
    content.addSubview(label)
    let detail = Self.label(
      window.detail(), size: 11, weight: .regular,
      frame: NSRect(x: titleX, y: y + size.height / 2 - 18, width: width, height: 16))
    detail.textColor = .tertiaryLabelColor
    content.addSubview(detail)
  }

  private static func overlay() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = .popUpMenu
    panel.hasShadow = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    let background = NSVisualEffectView()
    background.material = .hudWindow
    background.state = .active
    background.blendingMode = .behindWindow
    background.wantsLayer = true
    background.layer?.cornerRadius = 16
    background.layer?.masksToBounds = true
    panel.contentView = background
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

  private static func highlight(_ frame: NSRect) -> NSView {
    let view = NSView(frame: frame)
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
    view.layer?.cornerRadius = 10
    return view
  }

  private static func label(_ text: String, size: CGFloat, weight: NSFont.Weight, frame: NSRect) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: size, weight: weight)
    label.lineBreakMode = .byTruncatingTail
    label.frame = frame
    return label
  }
}

/// Thumbnails of windows, captured with ScreenCaptureKit, which needs the Screen Recording permission; each opening
/// of the switcher captures them again, the last capture showing until then, e.g. for a hidden app's windows.
final class WindowThumbnails {
  private let width: Int
  private var images: [UInt32: NSImage] = [:]
  private var requested: Set<UInt32> = []
  private var askedPermission = false

  /// Captures the windows `width` points wide.
  init(width: Int) {
    self.width = width
  }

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
    let width = self.width
    Task.detached {
      guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else {
        return
      }
      for id in missing {
        guard let window = content.windows.first(where: { $0.windowID == id }), window.frame.width > 0 else {
          continue
        }
        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = Int(CGFloat(width) * window.frame.height / window.frame.width)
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
