import AppKit
import NailgunCore
import NailgunKit

/// The ⌘Tab switcher's two overlays, crossing like the XrossMediaBar: the app row, horizontal and centered on the
/// screen, its apps numbered for ⌘1 to ⌘9, and the selected app's windows, a vertical column crossing the row at that
/// app, the selected window just below the row and the ones passed above it, each with when it was last switched to.
/// The selected window itself is focused while picking, so the column only lists titles. None takes the keyboard: the event tap does;
/// clicking an app or a window calls `onClick`, and the pointer moving over one calls `onHover`.
final class WindowSwitcherPanel {
  /// What was clicked: the app at an index of `visibleApps`, or the window at an index of the selected app's windows.
  enum Click {
    case app(Int)
    case window(Int)
  }

  /// Called on a click on an app of the row or a window of the column.
  var onClick: ((Click) -> Void)?
  /// Called when the pointer moves over an app of the row or a window of the column.
  var onHover: ((Click) -> Void)?

  private static let iconSize: CGFloat = 72
  private static let iconSpacing: CGFloat = 96
  private static let padding: CGFloat = 14
  private static let nameHeight: CGFloat = 22
  private static let queryHeight: CGFloat = 30
  private static let windowHeight: CGFloat = 40
  private static let gap: CGFloat = 4
  private static let columnWidth: CGFloat = 420

  private let row = WindowSwitcherPanel.overlay()
  private let column = WindowSwitcherPanel.overlay()
  /// The first app shown in the row, kept while the selection shows (see `SwitcherRow`).
  private var rowFirst: Int?
  /// The app and window the column is laid out around, kept while the pointer moves the selection.
  private var columnAnchor: (pid: Int32, window: Int?)?

  /// Shows `state` on the screen under the pointer. `byPointer` keeps the column where it is: moving it would bring
  /// another window under the pointer, which would select it, and so on.
  func show(_ state: WindowSwitcherState, byPointer: Bool = false) {
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
    guard let screen else {
      return
    }
    let visible = screen.visibleFrame
    let iconX = showRow(state, visible: visible)
    let pid = state.selectedApp?.pid ?? 0
    if !byPointer || columnAnchor?.pid != pid {
      columnAnchor = (pid, state.windowIndex)
    }
    showColumn(state, anchor: columnAnchor?.window, iconX: iconX, rowFrame: row.frame, visible: visible)
    column.orderFrontRegardless()
    row.orderFrontRegardless()
  }

  /// Hides the overlays.
  func hide() {
    rowFirst = nil
    columnAnchor = nil
    column.orderOut(nil)
    row.orderOut(nil)
  }

  /// Shows the app row centered in `visible`, the apps around the selected one when they do not all fit, and returns
  /// the screen x of the selected app's center.
  private func showRow(_ state: WindowSwitcherState, visible: CGRect) -> CGFloat {
    let apps = state.visibleApps
    let fitting = max(1, Int((visible.width - 80 - 2 * Self.padding) / Self.iconSpacing))
    let first = SwitcherRow.first(previous: rowFirst, selected: state.appIndex, count: apps.count, fitting: fitting)
    rowFirst = first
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
      content.addSubview(
        ClickArea(
          frame: NSRect(x: centerX - Self.iconSpacing / 2, y: 0, width: Self.iconSpacing, height: height),
          hover: { [weak self] in self?.onHover?(.app(index)) }
        ) { [weak self] in self?.onClick?(.app(index)) })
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

  /// Shows the selected app's windows as a column centered on `iconX`, crossing the row: the ones before `anchor` (the
  /// selected window, or the one selected before the pointer moved over the column) above it, the others below it.
  private func showColumn(
    _ state: WindowSwitcherState, anchor: Int?, iconX: CGFloat, rowFrame: NSRect, visible: CGRect
  ) {
    let windows = state.selectedApp?.windows ?? []
    guard !windows.isEmpty else {
      column.orderOut(nil)
      return
    }
    let step = Self.windowHeight + Self.gap
    let split = SwitcherColumn(
      count: windows.count, selected: anchor,
      aboveLimit: Int((visible.maxY - rowFrame.maxY - Self.padding) / step),
      belowLimit: Int((rowFrame.minY - visible.minY - Self.padding) / step))
    let below = CGFloat(split.below.count) * step + Self.padding
    let above = CGFloat(split.above.count) * step + Self.padding
    let x = min(max(iconX - Self.columnWidth / 2, visible.minX), visible.maxX - Self.columnWidth)
    let frame = NSRect(
      x: x, y: rowFrame.minY - below, width: Self.columnWidth, height: below + rowFrame.height + above)
    column.setFrame(frame, display: false)
    let content = Self.clear(column)

    var y = below + rowFrame.height + Self.gap
    for index in split.above {
      addWindow(windows[index], at: index, selected: index == state.windowIndex, y: y, in: content)
      y += step
    }
    y = below
    for index in split.below {
      y -= step
      addWindow(windows[index], at: index, selected: index == state.windowIndex, y: y, in: content)
    }
    let hidden = windows.count - split.above.count - split.below.count
    if hidden > 0 {
      content.addSubview(
        Self.label(
          "+\(hidden) more", size: 11, weight: .regular,
          frame: NSRect(x: Self.columnWidth - 100, y: 2, width: 90, height: 12)))
    }
  }

  private func addWindow(_ window: SwitcherWindow, at index: Int, selected: Bool, y: CGFloat, in content: NSView) {
    let frame = NSRect(
      x: Self.padding, y: y, width: content.bounds.width - 2 * Self.padding, height: Self.windowHeight)
    if selected {
      content.addSubview(Self.highlight(frame))
    }
    let label = Self.label(
      window.title.isEmpty ? "Untitled" : window.title, size: 14, weight: selected ? .medium : .regular,
      frame: NSRect(x: frame.minX + 10, y: y + 18, width: frame.width - 20, height: 18))
    label.textColor = selected ? .labelColor : .secondaryLabelColor
    label.alphaValue = window.isMinimized && !selected ? 0.5 : 1
    content.addSubview(label)
    let detail = Self.label(
      window.detail(), size: 11, weight: .regular,
      frame: NSRect(x: frame.minX + 10, y: y + 3, width: frame.width - 20, height: 14))
    detail.textColor = .tertiaryLabelColor
    content.addSubview(detail)
    content.addSubview(
      ClickArea(frame: frame, hover: { [weak self] in self?.onHover?(.window(index)) }) { [weak self] in
        self?.onClick?(.window(index))
      })
  }

  private static func overlay() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = .popUpMenu
    panel.hasShadow = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = false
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

/// A transparent area calling `action` on a click, even on the first click into the non-activating overlay, and
/// `hover` when the pointer moves over it: only a move, so an area drawn under a resting pointer leaves the selection
/// made with the keys.
private final class ClickArea: NSView {
  private let action: () -> Void
  private let hover: () -> Void

  init(frame: NSRect, hover: @escaping () -> Void, action: @escaping () -> Void) {
    self.action = action
    self.hover = hover
    super.init(frame: frame)
    addTrackingArea(
      NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
  }

  override func mouseMoved(with event: NSEvent) {
    hover()
  }

  required init?(coder: NSCoder) {
    return nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    return true
  }

  override func mouseDown(with event: NSEvent) {
    action()
  }
}
