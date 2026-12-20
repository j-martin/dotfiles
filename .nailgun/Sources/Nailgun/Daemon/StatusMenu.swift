import AppKit
import NailgunCore

/// A menu item calling a closure.
final class ActionItem: NSMenuItem {
  private let handler: () -> Void

  init(_ title: String, key: String = "", handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(runHandler), keyEquivalent: key)
    target = self
  }

  required init(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  /// The hotkey running the same action, e.g. `Hyper-Shift-Y`, shown right-aligned by `StatusMenu.showHints`.
  var hint: String?

  /// Runs its handler, as choosing it in the menu does, e.g. from the launcher.
  func run() {
    handler()
  }

  @objc private func runHandler() {
    handler()
  }
}

/// The menu bar icon of the daemon, its menu rebuilt by `items` each time it opens.
final class StatusMenu: NSObject, NSMenuDelegate {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let items: () -> [NSMenuItem]

  init(items: @escaping () -> [NSMenuItem]) {
    self.items = items
    super.init()
    // Keeps its position when the daemon restarts, e.g. on a restart.
    item.autosaveName = "nailgun"
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
  }

  /// Shows the SF Symbol `name` as the icon, with `toolTip`.
  func update(symbolName name: String, toolTip: String) {
    item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "nailgun")
    item.button?.image?.isTemplate = true
    item.button?.toolTip = toolTip
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    for entry in items() {
      menu.addItem(entry)
    }
    Self.showHints(in: menu)
  }

  /// Shows each `ActionItem`'s hint in grey after its title, right-aligned in one column, as a key equivalent would
  /// be: a key equivalent can only show the modifiers' symbols, not `Hyper`.
  private static func showHints(in menu: NSMenu) {
    let font = NSFont.menuFont(ofSize: 0)
    let width = { (text: String) in (text as NSString).size(withAttributes: [.font: font]).width }
    let hinted = menu.items.compactMap { $0 as? ActionItem }.filter { $0.hint != nil }
    let titles = hinted.map { width($0.title) }.max() ?? 0
    let hints = hinted.compactMap { $0.hint.map(width) }.max() ?? 0
    let style = NSMutableParagraphStyle()
    style.tabStops = [NSTextTab(textAlignment: .right, location: ceil(titles + 32 + hints))]
    for item in hinted {
      let title = NSMutableAttributedString(
        string: item.title, attributes: [.font: font, .paragraphStyle: style])
      title.append(
        NSAttributedString(
          string: "\t" + (item.hint ?? ""),
          attributes: [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.secondaryLabelColor]))
      item.attributedTitle = title
    }
    for item in menu.items {
      if let submenu = item.submenu {
        showHints(in: submenu)
      }
    }
  }
}
