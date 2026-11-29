import AppKit

/// Records screen lock, unlock, sleep and shutdown events in the nailgun log under the logger `activity`, for
/// `nailgun activity-hours`.
final class ActivityModule: Module {
  static let name = "activity"

  private var observers: [NSObjectProtocol] = []

  init(context: ModuleContext) {}

  func start() {
    let distributed = DistributedNotificationCenter.default()
    let workspace = NSWorkspace.shared.notificationCenter
    let sources: [(NotificationCenter, Notification.Name, String)] = [
      (distributed, Notification.Name("com.apple.screenIsLocked"), "lock"),
      (distributed, Notification.Name("com.apple.screenIsUnlocked"), "unlock"),
      (workspace, NSWorkspace.willSleepNotification, "sleep"),
      (workspace, NSWorkspace.willPowerOffNotification, "shutdown"),
    ]
    for (center, name, type) in sources {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
          StructuredLog.event(logger: Self.name, type: type)
        })
    }
  }
}
