import Foundation

/// How far a fine-tuning run is, estimated from how long the last runs of its kind took.
public struct DictationFineTuneEstimate: Equatable, Sendable {
  /// The kind of run the daemon starts and `nailgun dictation fine-tune` runs by default.
  public static let trainKind = "train"
  /// The kind of an `--eval-only` run.
  public static let evalKind = "eval"
  /// The kind of a `--skip-swap` run, trained but not converted.
  public static let trainOnlyKind = "train-only"
  /// How many of the last runs the estimate averages.
  public static let runsAveraged = 10

  /// The average duration of the runs, in seconds.
  public var averageSeconds: Double
  /// How many runs it averages.
  public var runs: Int

  /// Returns the estimate from the durations of the last runs, nil without any.
  public init?(seconds: [Double]) {
    let positive = seconds.filter { $0 > 0 }
    guard !positive.isEmpty else {
      return nil
    }
    averageSeconds = positive.reduce(0, +) / Double(positive.count)
    runs = positive.count
  }

  /// Returns the kind of a run: `eval` for `--eval-only`, `train-only` for `--skip-swap`, else `train`.
  public static func kind(evalOnly: Bool, skipSwap: Bool) -> String {
    if evalOnly {
      return evalKind
    }
    return skipSwap ? trainOnlyKind : trainKind
  }

  /// Returns the part done after `elapsed` seconds, at most 0.99 until the run ends.
  public func fraction(elapsed: Double) -> Double {
    return min(max(elapsed / averageSeconds, 0), 0.99)
  }

  /// Returns the progress after `elapsed` seconds, e.g. `▓▓▓▓░░░░░░ 40%, about 7 min left`.
  public func progress(elapsed: Double, width: Int = 10) -> String {
    let fraction = fraction(elapsed: elapsed)
    let filled = Int((fraction * Double(width)).rounded(.down))
    let bar = String(repeating: "▓", count: filled) + String(repeating: "░", count: width - filled)
    let left = averageSeconds - elapsed
    let rest =
      left > 0
      ? "about \(Self.duration(left)) left"
      : "longer than usual (\(Self.duration(averageSeconds)) on average)"
    return "\(bar) \(Int((fraction * 100).rounded(.down)))%, \(rest)"
  }

  /// Returns what to expect before the run, e.g. `about 12 min (the average of the last 3 runs)`.
  public var expected: String {
    let runs = runs == 1 ? "the last run" : "the average of the last \(runs) runs"
    return "about \(Self.duration(averageSeconds)) (\(runs))"
  }

  /// Returns `seconds` as `45 s`, `7 min` or `1 h 05 min`.
  public static func duration(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    if total < 60 {
      return "\(total) s"
    }
    let minutes = Int((seconds / 60).rounded())
    if minutes < 60 {
      return "\(minutes) min"
    }
    return String(format: "%d h %02d min", minutes / 60, minutes % 60)
  }
}
