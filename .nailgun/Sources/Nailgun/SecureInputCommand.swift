import AppKit
import NailgunCore
import NailgunKit

extension SecureInput {
  /// Returns the name of the app holding Secure Input, nil when it is off.
  static func holder() -> String? {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any], let pid = pid(session: session) else {
      return nil
    }
    return NSRunningApplication(processIdentifier: pid)?.localizedName ?? "process \(pid)"
  }

  /// Returns the holder message, or that Secure Input is off.
  static func status() -> String {
    return holder().map(message) ?? "Secure Input is off"
  }
}

/// `nailgun utils secure-input`: prints the app holding Secure Input, or that it is off.
enum SecureInputCommand {
  /// Runs the command with its `arguments`, those after `secure-input`.
  static func run(_ arguments: [String]) {
    guard arguments.isEmpty else {
      fail("Usage: nailgun utils secure-input")
    }
    print(SecureInput.status())
  }
}
