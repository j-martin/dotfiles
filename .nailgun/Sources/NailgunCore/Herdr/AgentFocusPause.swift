import Foundation

/// When focusing an agent in Herdr pauses the media: once as the focus lands on an agent pane, from another pane or
/// app, not again while it moves between agents nor once resumed by hand there; leaving Herdr for another app resumes
/// what that focus paused.
public struct AgentFocusPause: Equatable, Sendable {
  public enum Action: Equatable, Sendable {
    case pause
    case resume
  }

  /// Whether the focus was on an agent pane of Herdr, in front, at the last check.
  private var onAgent = false
  /// Whether a pause of the focus waits for Herdr to lose the front, to resume.
  private var pending = false

  public init() {}

  /// Returns what to do now that Herdr is in front or not, its focused pane being an agent's or not.
  public mutating func observe(herdrInFront: Bool, agentFocused: Bool) -> Action? {
    guard herdrInFront else {
      onAgent = false
      defer { pending = false }
      return pending ? .resume : nil
    }
    defer { onAgent = agentFocused }
    guard agentFocused, !onAgent else {
      return nil
    }
    pending = true
    return .pause
  }
}
