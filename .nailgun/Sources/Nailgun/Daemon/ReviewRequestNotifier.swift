import AppKit
import UserNotifications

/// Notifies the pull requests newly requested for my review, with a "Create review space" action running
/// `space review <url>`; clicking the notification opens the pull request.
final class ReviewRequestNotifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ReviewRequestNotifier()
  /// Notified at most per sync, the rest summed up in one more.
  static let maxPerSync = 5

  private static let category = "review-request"
  private static let createAction = "create-review-space"
  private var started = false

  /// Becomes the notification center's delegate, registers the action and asks to notify, once.
  func start() {
    guard !started else {
      return
    }
    started = true
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    let create = UNNotificationAction(identifier: Self.createAction, title: "Create review space", options: [])
    center.setNotificationCategories([
      UNNotificationCategory(identifier: Self.category, actions: [create], intentIdentifiers: [], options: [])
    ])
    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
      if !granted {
        Output.log(
          "Notifications not allowed: \(error.map { "\($0)" } ?? "denied")", level: "warning", logger: "spaces")
      }
    }
  }

  /// Notifies the `requests`, URL and title each.
  func notify(_ requests: [(url: String, title: String)]) {
    start()
    let center = UNUserNotificationCenter.current()
    for request in requests.prefix(Self.maxPerSync) {
      let content = UNMutableNotificationContent()
      content.title = "Review requested"
      content.body = request.title
      content.categoryIdentifier = Self.category
      content.userInfo = ["url": request.url]
      center.add(UNNotificationRequest(identifier: request.url, content: content, trigger: nil))
    }
    if requests.count > Self.maxPerSync {
      let content = UNMutableNotificationContent()
      content.title = "Review requested"
      content.body = "\(requests.count - Self.maxPerSync) more: hyper + shift + x lists them"
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let url = response.notification.request.content.userInfo["url"] as? String
    DispatchQueue.main.async {
      if let url {
        if response.actionIdentifier == Self.createAction {
          Daemon.postAction("spaces.run", arguments: ["review", url])
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let page = URL(string: url) {
          NSWorkspace.shared.open(page)
        }
      }
      completionHandler()
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }
}
