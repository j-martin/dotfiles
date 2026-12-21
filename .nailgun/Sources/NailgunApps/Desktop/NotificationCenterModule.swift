import AppKit
import NailgunCore
import NailgunKit

/// Opens or closes the latest notification through Accessibility, as clicking it at a fixed point missed it or hit its
/// text, which shows a menu.
package final class NotificationCenterModule: Module {
  package static let name = "notificationCenter"

  private let context: ModuleContext
  private let queue = DispatchQueue(label: "nailgun.notificationCenter")

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("notificationCenter.open") { [weak self] _ in
      self?.perform(.open)
    }
    context.automation.register("notificationCenter.close") { [weak self] _ in
      self?.perform(.close)
    }
  }

  /// Performs `action` on the latest notification in the background, showing an alert when there is none.
  private func perform(_ action: NotificationClick.Action) {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: NotificationClick.bundleID).first
    else {
      Alert.show("No Notification Center")
      return
    }
    let pid = app.processIdentifier
    queue.async {
      let done = Self.perform(action, pid: pid)
      if !done {
        DispatchQueue.main.async {
          Alert.show("No notification")
        }
      }
    }
  }

  /// Performs `action` on the latest notification of Notification Center at `pid`, returning whether it found one with
  /// that action. Blocks: not on the main thread.
  private static func perform(_ action: NotificationClick.Action, pid: pid_t) -> Bool {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    let windows: [AXUIElement] = Accessibility.value(app, kAXWindowsAttribute) ?? []
    var elements: [AXUIElement] = []
    for window in windows {
      collect(window, into: &elements, depth: 0)
    }
    guard let index = NotificationClick.latest(elements.map { Accessibility.value($0, kAXSubroleAttribute) }) else {
      return false
    }
    let notification = elements[index]
    var names: CFArray?
    AXUIElementCopyActionNames(notification, &names)
    guard let name = NotificationClick.action(action, in: names as? [String] ?? []) else {
      return false
    }
    return AXUIElementPerformAction(notification, name as CFString) == .success
  }

  /// Appends `element` and its descendants, depth first, to `elements`, down to a depth enough for the notifications.
  private static func collect(_ element: AXUIElement, into elements: inout [AXUIElement], depth: Int) {
    elements.append(element)
    guard depth < 8 else {
      return
    }
    let children: [AXUIElement] = Accessibility.value(element, kAXChildrenAttribute) ?? []
    for child in children {
      collect(child, into: &elements, depth: depth + 1)
    }
  }
}
