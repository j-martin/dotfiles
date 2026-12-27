import Foundation

/// Locks the screen at once, as ⌃⌘Q does, through `SACLockScreenImmediate` of the private login framework.
package enum ScreenLock {
  struct Failure: Error, CustomStringConvertible {
    var description: String
  }

  private static let framework = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"

  /// The mesh event and daemon action locking a Mac's screen.
  package static let action = "screen.lock"

  /// Locks the screen; throws when the framework or its function is missing, e.g. after a macOS change.
  package static func lock() throws {
    guard let handle = dlopen(framework, RTLD_LAZY) else {
      throw Failure(description: "Cannot load \(framework)")
    }
    defer { dlclose(handle) }
    guard let symbol = dlsym(handle, "SACLockScreenImmediate") else {
      throw Failure(description: "No SACLockScreenImmediate in \(framework)")
    }
    typealias Lock = @convention(c) () -> Int32
    _ = unsafeBitCast(symbol, to: Lock.self)()
  }
}
