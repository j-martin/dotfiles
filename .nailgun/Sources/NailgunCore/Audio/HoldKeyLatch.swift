import Foundation

/// When a push-to-talk key (e.g. F3, the dictation key) starts and stops: held, it goes on until the key is released;
/// tapped twice, it keeps going until the key is pressed again or Escape is. A single short tap resumes only once `window` passed without a second one, so a double tap never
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

  /// Starts latched, as after a double tap, e.g. a dictation started without the key: it goes on until the key is
  /// pressed.
  public mutating func latch() {
    self = HoldKeyLatch(window: window)
    latched = true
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
