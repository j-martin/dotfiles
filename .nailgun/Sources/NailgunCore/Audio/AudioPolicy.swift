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

  /// Returns the devices of `available` that `priority` names, in priority order, each as `available` spells it: names
  /// compared without case, accents, `Ø` or punctuation, so `RODE VideoMic GO II` finds `RØDE VideoMic GO II`.
  public static func connected(priority: [String], available: [String]) -> [String] {
    return priority.compactMap { name in
      available.first { deviceKey($0) == deviceKey(name) }
    }
  }

  /// Returns the devices of `available` that rank above `device` in `priority`, see `connected`, all of them when it
  /// ranks nowhere.
  public static func ranking(above device: String, priority: [String], available: [String]) -> [String] {
    let ranked = connected(priority: priority, available: available)
    guard let index = ranked.firstIndex(where: { deviceKey($0) == deviceKey(device) }) else {
      return ranked
    }
    return Array(ranked[..<index])
  }

  /// Returns `name` reduced to what tells two device names apart: lowercase letters and digits, accents and the
  /// letters macOS spells otherwise (`Ø`, `Æ`, `ß`) folded.
  static func deviceKey(_ name: String) -> String {
    let folded = name.lowercased().replacingOccurrences(of: "ø", with: "o").replacingOccurrences(of: "æ", with: "ae")
      .replacingOccurrences(of: "ß", with: "ss").folding(
        options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
    return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
  }

  /// Whether the output is muted or at volume 0, so the media playing must be paused.
  public static func isSilenced(muted: Bool, volume: Double?) -> Bool {
    return muted || (volume.map { $0 <= 0 } ?? false)
  }
}
