import AppKit
import NailgunCore

/// A menu item calling a closure.
package final class ActionItem: NSMenuItem {
  private let handler: () -> Void

  package init(_ title: String, key: String = "", handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(runHandler), keyEquivalent: key)
    target = self
  }

  package required init(coder: NSCoder) {
    fatalError("init(coder:) is not used")
  }

  /// The hotkey running the same action, e.g. `Hyper-Shift-Y`, shown right-aligned by `StatusMenu.showHints`.
  package var hint: String?

  /// Runs its handler, as choosing it in the menu does, e.g. from the launcher.
  package func run() {
    handler()
  }

  @objc private func runHandler() {
    handler()
  }
}
