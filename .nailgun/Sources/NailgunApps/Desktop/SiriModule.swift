import AppKit
import ApplicationServices
import NailgunKit

/// Toggles Siri: closes its dialog when shown, otherwise invokes it.
package final class SiriModule: Module {
  package static let name = "siri"

  static let path = "/System/Applications/Siri.app"
  /// The Siri dialog is owned by this process, not by Siri.app itself.
  static let dialogBundleID = "com.apple.campo"

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("siri.trigger") { [weak self] _ in self?.trigger() }
  }

  /// Closes the Siri dialog when shown, otherwise invokes Siri.
  func trigger() {
    let windows = Self.dialogWindows()
    if !windows.isEmpty {
      for window in windows {
        Self.close(window)
      }
      return
    }
    NSWorkspace.shared.openApplication(
      at: URL(fileURLWithPath: Self.path), configuration: NSWorkspace.OpenConfiguration()
    ) { [context] _, error in
      if let error {
        context.log("Could not open Siri: \(error)", level: "error", logger: Self.name)
      }
    }
  }

  private static func dialogWindows() -> [AXUIElement] {
    return NSRunningApplication.runningApplications(withBundleIdentifier: dialogBundleID).flatMap {
      app -> [AXUIElement] in
      guard !app.isHidden else {
        return []
      }
      let element = AXUIElementCreateApplication(app.processIdentifier)
      AXUIElementSetMessagingTimeout(element, 1)
      let windows: [AXUIElement] = Accessibility.value(element, kAXWindowsAttribute) ?? []
      return windows.filter { (Accessibility.value($0, kAXMinimizedAttribute) as Bool?) != true }
    }
  }

  private static func close(_ window: AXUIElement) {
    if let button: AXUIElement = Accessibility.value(window, kAXCloseButtonAttribute) {
      AXUIElementPerformAction(button, kAXPressAction as CFString)
    }
  }
}
