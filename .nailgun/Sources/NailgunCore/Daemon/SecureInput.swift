import Foundation

/// macOS Secure Input, turned on by password fields and some apps, during which nailgun's key tap receives no keys,
/// so snippets do not expand.
public enum SecureInput {
  /// Key of the session dictionary holding the process that turned it on.
  public static let pidKey = "kCGSSessionSecureInputPID"

  /// Returns the process ID that turned Secure Input on, from the `CGSessionCopyCurrentDictionary` dictionary, nil
  /// when it is off.
  public static func pid(session: [String: Any]) -> Int32? {
    guard let pid = (session[pidKey] as? NSNumber)?.int32Value, pid > 0 else {
      return nil
    }
    return pid
  }

  /// Returns the message naming `app`, the app holding Secure Input.
  public static func message(app: String) -> String {
    return "Secure Input is on, held by \(app): snippets cannot expand until it is released"
  }

  /// Watches who holds Secure Input across checks, telling once per holder.
  public struct Watch: Equatable, Sendable {
    /// The holder seen at the last check, nil when it was off.
    public private(set) var holder: String?

    /// Returns a watch that has seen nothing held.
    public init() {}

    /// Records the `holder` of a check, nil when it is off. Returns the message to alert with when an app took it, or
    /// another app took it over; nil while the same app keeps it or once it is released.
    public mutating func update(holder: String?) -> String? {
      defer { self.holder = holder }
      guard let holder, holder != self.holder else {
        return nil
      }
      return SecureInput.message(app: holder)
    }
  }
}
