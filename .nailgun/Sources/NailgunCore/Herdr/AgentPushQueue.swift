import Foundation

/// The blocked agents to push to the devices once the user is away: kept from the moment they turn blocked until the
/// waiting overlay was left alone long enough (`HerdrWaitingOverlay`), then pushed once each, if still blocked.
public struct AgentPushQueue: Equatable, Sendable {
  private var pending: [String: HerdrNotification] = [:]

  public init() {}

  /// Keeps `notification` of an agent turning blocked, replacing an earlier one of its terminal.
  public mutating func add(_ notification: HerdrNotification) {
    guard notification.status == "blocked" else {
      return
    }
    pending[notification.terminal] = notification
  }

  /// Returns the notifications of the agents still `blocked`, oldest first, and forgets every one kept.
  public mutating func due(blocked: Set<String>) -> [HerdrNotification] {
    let due = pending.values.filter { blocked.contains($0.terminal) }.sorted { $0.date < $1.date }
    pending = [:]
    return due
  }
}
