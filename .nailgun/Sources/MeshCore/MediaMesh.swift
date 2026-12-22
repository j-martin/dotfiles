import Foundation

/// The media events of the mesh, shared by the Macs and the app: every machine pauses, then only one resumes, the one
/// that paused last, Music losing to any other player.
public enum MediaMesh {
  /// Pauses every player of the machine, replying how many it paused.
  public static let pauseEvent = "media.pause"
  /// Keeps the players paused, e.g. while another machine dictates, until `releaseHoldPauseEvent`.
  public static let holdPauseEvent = "media.holdPause"
  public static let releaseHoldPauseEvent = "media.releaseHoldPause"
  /// Replies what the machine's last pause paused and when (`reply`), nothing when it has nothing to resume.
  public static let resumableEvent = "media.resumable"
  /// Resumes what the machine's last pause paused.
  public static let resumeEvent = "media.resume"
  private static let music = "music"
  private static let other = "other"

  /// What a machine paused last, to resume.
  public struct Paused: Equatable, Sendable {
    public var machine: String
    public var pausedAt: Date
    /// Whether it paused Music only.
    public var musicOnly: Bool

    public init(machine: String, pausedAt: Date, musicOnly: Bool) {
      self.machine = machine
      self.pausedAt = pausedAt
      self.musicOnly = musicOnly
    }
  }

  /// Returns what pausing everywhere tells once `count` machines paused something, nil when none did: then a toggle,
  /// e.g. the watch's play/pause, resumes instead.
  public static func pausedSummary(_ count: Int) -> String? {
    guard count > 0 else {
      return nil
    }
    return "Paused on \(count) machine" + (count == 1 ? "" : "s")
  }

  /// Returns what resuming tells once it resumed on `machine`, nil when nothing was paused.
  public static func resumedSummary(_ machine: String?) -> String {
    return machine.map { "Resumed on \($0)" } ?? "Nothing to pause or resume"
  }

  /// Returns the reply of `resumableEvent` for a pause at `pausedAt`, of Music only or not.
  public static func reply(pausedAt: Date, musicOnly: Bool) -> [String] {
    return [String(Int(pausedAt.timeIntervalSince1970)), musicOnly ? music : other]
  }

  /// Returns what `machine` paused from its reply to `resumableEvent`, nil when it has nothing to resume.
  public static func paused(by machine: String, reply arguments: [String]) -> Paused? {
    guard arguments.count == 2, let seconds = Double(arguments[0]), [music, other].contains(arguments[1]) else {
      return nil
    }
    return Paused(
      machine: machine, pausedAt: Date(timeIntervalSince1970: seconds), musicOnly: arguments[1] == music)
  }

  /// Returns the one machine to resume: the one that paused last a player other than Music, else the one that paused
  /// Music last; nil when none paused anything.
  public static func choose(_ paused: [Paused]) -> String? {
    let others = paused.filter { !$0.musicOnly }
    return (others.isEmpty ? paused : others).max { $0.pausedAt < $1.pausedAt }?.machine
  }
}
