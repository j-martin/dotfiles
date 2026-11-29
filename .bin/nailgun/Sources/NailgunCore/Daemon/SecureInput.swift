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
}
