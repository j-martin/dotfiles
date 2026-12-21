import CoreGraphics
import Foundation

/// `nailgun apps display|messages ...`: system settings and Messages, printing JSON.
package enum SystemCommand {
  static let usage = """
    Usage:
      nailgun apps display brightness [value]     Print, or set from 0 to 1, the brightness of the main display
      nailgun apps messages send <recipient> <text>  Send an iMessage
    """

  enum Failure: Error, CustomStringConvertible {
    case unavailable(String)
    case invalidValue(String)

    var description: String {
      switch self {
      case .unavailable(let what): return "\(what) is not available"
      case .invalidValue(let value): return "Expected a brightness from 0 to 1, got \(value)"
      }
    }
  }

  /// Runs the `display` or `messages` subcommand in `arguments`.
  package static func run(_ arguments: [String]) {
    do {
      switch (arguments.first, arguments.dropFirst().first) {
      case ("display", "brightness") where arguments.count == 2:
        print(try Brightness.get())
      case ("display", "brightness") where arguments.count == 3:
        guard let value = Float(arguments[2]), (0...1).contains(value) else {
          throw Failure.invalidValue(arguments[2])
        }
        try Brightness.set(value)
        print(value)
      case ("messages", "send") where arguments.count == 4:
        try sendMessage(to: arguments[2], text: arguments[3])
        print("{}")
      default:
        fail(usage)
      }
    } catch {
      fail("\(error)")
    }
  }

  /// Sends `text` to `recipient`, a phone number or email, with the first iMessage account.
  package static func sendMessage(to recipient: String, text: String) throws {
    try AppleScript.run(
      """
      tell application "Messages"
        set targetService to 1st account whose service type = iMessage
        set targetParticipant to participant \(AppleScript.literal(recipient)) of targetService
        send \(AppleScript.literal(text)) to targetParticipant
      end tell
      """)
  }

  /// The brightness of the main display, through the private DisplayServices framework since the public IOKit
  /// display API does not work on Apple silicon.
  package enum Brightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let framework = dlopen(
      "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static func symbol<T>(_ name: String, as type: T.Type) throws -> T {
      guard let framework, let pointer = dlsym(framework, name) else {
        throw Failure.unavailable(name)
      }
      return unsafeBitCast(pointer, to: type)
    }

    /// Returns the brightness of the main display, from 0 to 1.
    static func get() throws -> Float {
      var value: Float = 0
      let status = try symbol("DisplayServicesGetBrightness", as: Getter.self)(CGMainDisplayID(), &value)
      if status != 0 {
        throw Failure.unavailable("The brightness of the main display")
      }
      return value
    }

    /// Sets the brightness of the main display, from 0 to 1.
    static func set(_ value: Float) throws {
      let status = try symbol("DisplayServicesSetBrightness", as: Setter.self)(CGMainDisplayID(), value)
      if status != 0 {
        throw Failure.unavailable("The brightness of the main display")
      }
    }
  }
}
