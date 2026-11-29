import CoreGraphics

/// Where to click the notifications.
public enum NotificationClick {
  /// Height of the screen of the laptops with a notch, whose notifications sit lower.
  public static let notchScreenHeight: CGFloat = 1125

  /// Offsets from the right and top edge of the latest notification.
  public static let open = (x: CGFloat(120), y: CGFloat(70))
  public static let close = (x: CGFloat(355), y: CGFloat(50))

  /// Returns the point to click, `offsetX` from the right edge of the primary screen `frame` and `offsetY` from its
  /// top, lower on a screen with a notch.
  public static func point(in frame: CGRect, offsetX: CGFloat, offsetY: CGFloat) -> CGPoint {
    let notch: CGFloat = frame.height == notchScreenHeight ? 40 : 0
    return CGPoint(x: frame.width - offsetX, y: offsetY + notch)
  }
}
