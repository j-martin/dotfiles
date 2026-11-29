import Foundation

/// The pure decisions of the audio module: volumes and the input device priority.
public enum AudioPolicy {
  /// Volume, in percent, of a device without a configured one.
  public static let fallbackVolume = 15

  /// What a volume change does to the output device.
  public enum VolumeChange: Equatable, Sendable {
    case mute
    case set(Int)
  }

  /// Returns the volume change of raising the volume `current`, in percent, by `increment`: muted at or below 0.
  public static func volumeChange(current: Double, by increment: Double) -> VolumeChange {
    let value = Int((current + increment).rounded(.up))
    return value <= 0 ? .mute : .set(min(value, 100))
  }

  /// Returns the configured volume of the device `name`, or `fallbackVolume`.
  public static func defaultVolume(of name: String, volumes: [String: Int]) -> Int {
    return volumes[name] ?? fallbackVolume
  }

  /// Returns the names of `priority` that are in `available`, in priority order.
  public static func connected(priority: [String], available: [String]) -> [String] {
    return priority.filter { available.contains($0) }
  }

  /// Whether the output is muted or at volume 0, so the media playing must be paused.
  public static func isSilenced(muted: Bool, volume: Double?) -> Bool {
    return muted || (volume.map { $0 <= 0 } ?? false)
  }
}
