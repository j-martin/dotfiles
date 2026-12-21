import AppKit
import NailgunCore
import NailgunKit

/// Shows the Activity Monitor CPU history in a small window on the laptop screen.
package final class ActivityMonitorModule: Module {
  package static let name = "activityMonitor"

  private static let appName = "Activity Monitor"
  private static let unit: [Double] = [0.85, 0.9, 0.1, 0.1]
  private static let key1: CGKeyCode = 18
  private static let key2: CGKeyCode = 19

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("activityMonitor.open") { _ in Self.open() }
  }

  /// Focuses Activity Monitor, opens its CPU history, and puts its window at the bottom right of the laptop screen.
  static func open() {
    AppSwitcher.launchOrCycleFocus(appName) { ok in
      guard ok else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
        KeyPoster.press(key2, flags: .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
          place()
        }
      }
    }
  }

  private static func place() {
    guard let window = Window.focused() else {
      return
    }
    if let screen = Screens.builtIn {
      window.frame = WindowGeometry.frame(unit: unit, in: screen)
    }
    KeyPoster.press(key1, flags: .maskCommand)
  }
}
