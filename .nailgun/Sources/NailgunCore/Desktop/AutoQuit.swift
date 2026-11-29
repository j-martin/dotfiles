import Foundation

/// An app quit once unused.
public struct AutoQuitApp: Equatable, Sendable, Codable {
  public var bundleId: String
  /// Seconds unused before it is quit, `AutoQuit.defaultTtlSeconds` when nil.
  public var ttlSeconds: Double?
  /// Seconds a warning is shown before it is quit, no warning when nil.
  public var warnSeconds: Double?

  public init(bundleId: String, ttlSeconds: Double? = nil, warnSeconds: Double? = nil) {
    self.bundleId = bundleId
    self.ttlSeconds = ttlSeconds
    self.warnSeconds = warnSeconds
  }
}

/// What to do with an app that is not used.
public enum AutoQuitAction: Equatable, Sendable {
  case none, warn, quit
}

/// The decisions of auto quit.
public enum AutoQuit {
  /// Seconds an app can stay unused before being quit, when it does not set its own `ttlSeconds`.
  public static let defaultTtlSeconds: Double = 2 * 60 * 60
  /// Seconds before warning again when the user picks `Ask again in an hour`.
  public static let askAgainSeconds: Double = 60 * 60
  /// Seconds between checks.
  public static let checkInterval: TimeInterval = 60

  /// The apps of the default configuration.
  public static let defaultApps = [
    AutoQuitApp(bundleId: "com.apple.weather", ttlSeconds: 30),
    AutoQuitApp(bundleId: "com.autodesk.fusion360", warnSeconds: 60 * 60),
    AutoQuitApp(bundleId: "com.bambulab.bambu-studio", warnSeconds: 60 * 60),
  ]

  /// Decides what to do with an app unused for `unusedSeconds`. Apps with `warnSeconds` are only quit once the
  /// warning has been out for `warnSeconds`, so the warning is never shorter even if the timer did not run, e.g.
  /// while asleep.
  /// - Parameters:
  ///   - sinceWarnedSeconds: seconds since the warning was sent, nil when not warned.
  ///   - untilAskAgainSeconds: seconds left before warning again, nil when not asked to.
  public static func action(
    _ config: AutoQuitApp, unusedSeconds: Double, sinceWarnedSeconds: Double? = nil,
    untilAskAgainSeconds: Double? = nil, defaultTtl: Double = defaultTtlSeconds
  ) -> AutoQuitAction {
    let ttl = config.ttlSeconds ?? defaultTtl
    guard let warnSeconds = config.warnSeconds else {
      return unusedSeconds >= ttl ? .quit : .none
    }
    if let sinceWarnedSeconds {
      return sinceWarnedSeconds >= warnSeconds ? .quit : .none
    }
    if let untilAskAgainSeconds {
      return untilAskAgainSeconds <= 0 ? .warn : .none
    }
    return unusedSeconds >= ttl - warnSeconds ? .warn : .none
  }
}
