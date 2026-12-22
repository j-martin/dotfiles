import Foundation

/// Tells which machines joined the mesh or left it, from the machines reachable each time it is checked: a machine
/// leaves once out of reach for `graceSeconds`, so a link relinking after a blip of the network tells nothing.
public struct MeshPresence {
  /// A machine that joined the mesh, or left it.
  public enum Change: Equatable, Sendable {
    case joined(String)
    case left(String)
  }

  public let graceSeconds: TimeInterval
  /// The machines told present, nil before the first check, whose machines were already there.
  private var present: Set<String>?
  /// Since when each machine told present is out of reach.
  private var missingSince: [String: Date] = [:]

  public init(graceSeconds: TimeInterval = 20) {
    self.graceSeconds = graceSeconds
  }

  /// Returns the changes since the last check, now that `reachable` are the machines reachable, this one left out.
  public mutating func update(_ reachable: Set<String>, at now: Date) -> [Change] {
    guard var present else {
      self.present = reachable
      return []
    }
    var changes: [Change] = []
    for machine in reachable.sorted() where missingSince.removeValue(forKey: machine) == nil {
      if present.insert(machine).inserted {
        changes.append(.joined(machine))
      }
    }
    for machine in present.subtracting(reachable).sorted() {
      let since = missingSince[machine] ?? now
      missingSince[machine] = since
      if now.timeIntervalSince(since) >= graceSeconds {
        present.remove(machine)
        missingSince[machine] = nil
        changes.append(.left(machine))
      }
    }
    self.present = present
    return changes
  }
}
