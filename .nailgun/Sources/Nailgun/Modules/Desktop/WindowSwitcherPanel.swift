import AppKit
import NailgunCore
import ScreenCaptureKit

/// The ⌘Tab switcher's panel: the app row at the bottom, the selected app's window stack above it, its front window
/// nearest the row, and the typed query on top. It never takes the keyboard: the event tap does.
final class WindowSwitcherPanel {
  private static let iconSize: CGFloat = 72
  private static let padding: CGFloat = 12
  private static let nameHeight: CGFloat = 22
  private static let thumbnailSize = CGSize(width: 144, height: 90)
  private static let stackWidth: CGFloat = 620
  private static let stackRowHeight = thumbnailSize.height + 12
  private static let maxStackRows = 6
  private static let queryHeight: CGFloat = 34

  private let panel = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
  private let background = NSVisualEffectView()

  init() {
    panel.level = .popUpMenu
    panel.hasShadow = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.appearance = NSAppearance(named: .darkAqua)
    background.material = .hudWindow
    background.state = .active
    background.blendingMode = .behindWindow
    background.wantsLayer = true
    background.layer?.cornerRadius = 18
    background.layer?.masksToBounds = true
    panel.contentView = background
  }

  /// Shows `state` on the screen under the pointer, with the thumbnails `thumbnail` has.
  func show(_ state: WindowSwitcherState, thumbnail: (UInt32) -> NSImage?) {
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    guard let screen else {
      return
    }
    let apps = state.visibleApps
    let maxWidth = screen.visibleFrame.width - 80
    let iconSize = min(Self.iconSize, (maxWidth - Self.padding) / CGFloat(max(apps.count, 1)) - Self.padding)
    let rowWidth = CGFloat(apps.count) * (iconSize + Self.padding) + Self.padding
    let stack = Self.stackWindows(state)
    let width = min(max(rowWidth, stack.rows.isEmpty && state.query.isEmpty ? 0 : Self.stackWidth, 240), maxWidth)
    let rowHeight = iconSize + 2 * Self.padding + Self.nameHeight
    let stackHeight = CGFloat(stack.rows.count) * Self.stackRowHeight + (stack.rows.isEmpty ? 0 : Self.padding)
    let queryHeight = state.query.isEmpty ? 0 : Self.queryHeight
    let height = rowHeight + stackHeight + queryHeight

    for view in background.subviews {
      view.removeFromSuperview()
    }
    var x = (width - rowWidth) / 2 + Self.padding
    for (index, app) in apps.enumerated() {
      let frame = NSRect(x: x, y: Self.padding + Self.nameHeight, width: iconSize, height: iconSize)
      if index == state.appIndex {
        background.addSubview(Self.highlight(frame.insetBy(dx: -Self.padding / 2, dy: -Self.padding / 2)))
      }
      let icon = NSImageView(frame: frame)
      icon.image = NSRunningApplication(processIdentifier: app.pid)?.icon
      icon.imageScaling = .scaleProportionallyUpOrDown
      background.addSubview(icon)
      x += iconSize + Self.padding
    }
    let name = Self.label(
      state.selectedApp?.name ?? "No match", size: 14, weight: .medium,
      frame: NSRect(x: Self.padding, y: 6, width: width - 2 * Self.padding, height: 18))
    name.alignment = .center
    background.addSubview(name)

    var y = rowHeight
    for (offset, window) in stack.rows.enumerated() {
      let index = stack.first + offset
      let rowFrame = NSRect(x: Self.padding, y: y, width: width - 2 * Self.padding, height: Self.stackRowHeight - 4)
      if index == state.windowIndex {
        background.addSubview(Self.highlight(rowFrame))
      }
      let imageFrame = NSRect(
        x: rowFrame.minX + 6, y: rowFrame.minY + (rowFrame.height - Self.thumbnailSize.height) / 2,
        width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
      let image = NSImageView(frame: imageFrame)
      image.imageScaling = .scaleProportionallyUpOrDown
      image.image =
        thumbnail(window.id) ?? state.selectedApp.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.icon }
      image.alphaValue = window.isMinimized ? 0.5 : 1
      background.addSubview(image)
      let titleX = imageFrame.maxX + 12
      let title = Self.label(
        window.title.isEmpty ? "Untitled" : window.title, size: 14, weight: .regular,
        frame: NSRect(x: titleX, y: rowFrame.midY - 10, width: rowFrame.maxX - titleX - 8, height: 20))
      title.textColor = window.isMinimized ? .secondaryLabelColor : .labelColor
      background.addSubview(title)
      y += Self.stackRowHeight
    }
    if stack.hidden > 0 {
      let more = Self.label(
        "+\(stack.hidden) more", size: 11, weight: .regular,
        frame: NSRect(x: width - 120, y: y - 16, width: 108, height: 14))
      more.alignment = .right
      more.textColor = .secondaryLabelColor
      background.addSubview(more)
    }
    if !state.query.isEmpty {
      let query = Self.label(
        state.query, size: 20, weight: .light,
        frame: NSRect(
          x: Self.padding + 6, y: height - Self.queryHeight + 4, width: width - 2 * Self.padding, height: 26))
      background.addSubview(query)
    }

    let visible = screen.visibleFrame
    panel.setFrame(
      NSRect(x: visible.midX - width / 2, y: visible.midY - rowHeight / 2, width: width, height: height), display: true)
    panel.orderFrontRegardless()
  }

  /// Hides the panel.
  func hide() {
    panel.orderOut(nil)
  }

  /// The windows of the stack shown around the selected one, the first one's index, and how many are left out.
  private static func stackWindows(_ state: WindowSwitcherState) -> (rows: [SwitcherWindow], first: Int, hidden: Int) {
    let windows = state.selectedApp?.windows ?? []
    let first = max(0, min((state.windowIndex ?? 0) - maxStackRows / 2, windows.count - maxStackRows))
    let rows = Array(windows.dropFirst(first).prefix(maxStackRows))
    return (rows, first, windows.count - rows.count)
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
