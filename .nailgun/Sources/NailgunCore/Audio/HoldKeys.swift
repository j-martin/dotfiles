import Foundation

/// The keys pausing the players while held (see `HoldKeyLatch`): some always, e.g. F3 for Granola's dictation, others
/// only while their app runs, e.g. F4 for MacParakeet's.
public struct HoldKeys: Equatable, Sendable {
  /// The keys (virtual key codes) that always pause.
  public var always: Set<Int64>
  /// The keys that pause only while the app of their bundle identifier runs.
  public var whileRunning: [String: Set<Int64>]

  /// Returns the keys of `always`, and of `whileRunning` by bundle identifier.
  public init(always: [Int] = [], whileRunning: [String: [Int]] = [:]) {
    self.always = Set(always.map(Int64.init))
    self.whileRunning = whileRunning.mapValues { Set($0.map(Int64.init)) }
  }

  /// Every key that can pause, whether its app runs or not.
  public var all: Set<Int64> {
    return whileRunning.values.reduce(always) { $0.union($1) }
  }

  /// Whether pressing `keyCode` pauses, `running` telling whether the app of a bundle identifier runs.
  public func pauses(_ keyCode: Int64, running: (String) -> Bool) -> Bool {
    return always.contains(keyCode) || whileRunning.contains { app, keys in keys.contains(keyCode) && running(app) }
  }
}
