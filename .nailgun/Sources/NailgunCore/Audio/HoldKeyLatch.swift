import Foundation

/// When a key pausing the players (e.g. F3, Granola's dictation key) pauses and resumes them: held, they pause until
/// it is released; tapped twice, as Granola does to keep listening, they stay paused until it is pressed again or
/// Escape is. A single short tap resumes only once `window` passed without a second one, so a double tap never
/// resumes in between.
public struct HoldKeyLatch: Equatable, Sendable {
  /// What the players should do after a key event.
  public enum Action: Equatable, Sendable {
    case pause
    case resume
    case none
  }

  /// Seconds within which a press is short, and within which a second tap makes a double tap.
  public var window: TimeInterval
  /// Whether a double tap keeps the players paused.
  public private(set) var latched = false
  private var downAt: Date?
  private var tapUpAt: Date?
  private var ignoresNextUp = false

  /// Returns a latch whose short presses and double taps fit in `window` seconds.
  public init(window: TimeInterval = 0.4) {
    self.window = window
  }

  /// The key went down at `now`.
  public mutating func down(at now: Date) -> Action {
    if latched {
      latched = false
      ignoresNextUp = true
      return .resume
    }
    if let tapUpAt, now.timeIntervalSince(tapUpAt) <= window {
      self.tapUpAt = nil
      latched = true
      ignoresNextUp = true
      return .none
    }
    let wasPaused = tapUpAt != nil
    tapUpAt = nil
    downAt = now
    return wasPaused ? .none : .pause
  }

  /// The key went up at `now`: a hold ends, resuming; a short tap waits for `tapExpired(at:)`, due `window` later.
  public mutating func up(at now: Date) -> Action {
    if ignoresNextUp {
      ignoresNextUp = false
      return .none
    }
    guard let downAt else {
      return .none
    }
    self.downAt = nil
    if now.timeIntervalSince(downAt) <= window {
      tapUpAt = now
      return .none
    }
    return .resume
  }

  /// Called `window` after a short tap went up, at `now`: resumes when no second tap came.
  public mutating func tapExpired(at now: Date) -> Action {
    guard let tapUpAt, now.timeIntervalSince(tapUpAt) >= window else {
      return .none
    }
    self.tapUpAt = nil
    return .resume
  }

  /// Escape went down: ends a double tap's pause.
  public mutating func escape() -> Action {
    guard latched else {
      return .none
    }
    latched = false
    return .resume
  }
}
