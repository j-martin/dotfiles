import AppKit
import NailgunCore

/// Clicks the latest notification or its close button.
final class NotificationCenterModule: Module {
  static let name = "notificationCenter"

  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("notificationCenter.open") { _ in
      Self.click(NotificationClick.open)
    }
    context.automation.register("notificationCenter.close") { _ in
      Self.click(NotificationClick.close)
    }
  }

  private static func click(_ offset: (x: CGFloat, y: CGFloat)) {
    guard let screen = NSScreen.screens.first else {
      return
    }
    let previous = CGEvent(source: nil)?.location ?? .zero
    let target = NotificationClick.point(in: screen.frame, offsetX: offset.x, offsetY: offset.y)
    CGWarpMouseCursorPosition(target)
    // The pointer has to rest on the notification for it to take the click.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: target, mouseButton: .left)
        event?.setIntegerValueField(.eventSourceUserData, value: KeyPoster.marker)
        event?.post(tap: .cghidEventTap)
      }
      CGWarpMouseCursorPosition(previous)
    }
  }
}
