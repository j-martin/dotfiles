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

  /// Shows `chord` as its key equivalent, e.g. ⌃⌥⇧⌘Y, the hotkey running the same action; nothing when nil or when a
  /// menu cannot show its key.
  func show(_ chord: KeyChord?) {
    guard let chord, let key = chord.menuKey else {
      return
    }
    let flags: [Modifier: NSEvent.ModifierFlags] = [.cmd: .command, .alt: .option, .ctrl: .control, .shift: .shift]
    keyEquivalent = key
    keyEquivalentModifierMask = NSEvent.ModifierFlags(chord.modifiers.compactMap { flags[$0] })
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
  }
}
