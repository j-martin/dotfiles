/// Picks the latest notification of Notification Center's Accessibility tree, and its action to open or close it.
public enum NotificationClick {
  /// Bundle identifier of the Notification Center process showing the notifications.
  public static let bundleID = "com.apple.notificationcenterui"

  /// What to do to the notification.
  public enum Action: Sendable {
    case open, close
  }

  /// Subroles of a notification, a banner or an alert, alone.
  private static let notificationSubroles: Set<String> = ["AXNotificationCenterBanner", "AXNotificationCenterAlert"]
  /// Subroles of the notifications of one app stacked together.
  private static let stackSubroles: Set<String> = [
    "AXNotificationCenterBannerStack", "AXNotificationCenterAlertStack",
  ]
  /// Names of the custom actions closing a notification, or the notifications of a stack.
  private static let closeNames: Set<String> = ["Close", "Clear All"]

  /// Returns the index in `subroles`, in the tree's depth-first order, of the latest notification: the first one alone,
  /// else the first stack, nil without any.
  public static func latest(_ subroles: [String?]) -> Int? {
    return subroles.firstIndex { $0.map(notificationSubroles.contains) == true }
      ?? subroles.firstIndex { $0.map(stackSubroles.contains) == true }
  }

  /// Returns the one of a notification's Accessibility `actions` to perform: `AXPress` to open it, the custom `Close`
  /// (`Name:Close` then its target) or `Clear All` action to close it, nil when it has none.
  public static func action(_ action: Action, in actions: [String]) -> String? {
    switch action {
    case .open:
      return actions.first { $0 == "AXPress" }
    case .close:
      return actions.first { name in
        let first = name.split(separator: "\n").first.map(String.init) ?? name
        return first.hasPrefix("Name:") && closeNames.contains(String(first.dropFirst("Name:".count)))
      }
    }
  }
}
