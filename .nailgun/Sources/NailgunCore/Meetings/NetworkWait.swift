import Foundation

/// How long to wait for the network after a wake before restarting an app that needs it.
public struct NetworkWait: Equatable, Sendable {
  public var timeout: TimeInterval
  public var pollInterval: TimeInterval

  public init(timeout: TimeInterval = 300, pollInterval: TimeInterval = 5) {
    self.timeout = timeout
    self.pollInterval = pollInterval
  }

  /// Returns whether to stop waiting: the network is `reachable`, or `elapsed` seconds is more than the timeout.
  public func isDone(reachable: Bool, elapsed: TimeInterval) -> Bool {
    return reachable || elapsed > timeout
  }
}
