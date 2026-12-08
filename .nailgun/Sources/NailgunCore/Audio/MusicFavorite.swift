import Foundation

/// Favoriting Music's current track: the script and the alert it shows.
public enum MusicFavorite {
  /// AppleScript favoriting the current track of `app` and returning `{was favorited, artist, name}`. Music named the
  /// property `loved` before macOS 14.
  public static func script(app: String = "Music") -> String {
    return """
      tell application "\(app)"
        set wasFavorited to favorited of current track
        set favorited of current track to true
        return {wasFavorited, artist of current track, name of current track}
      end tell
      """
  }

  /// Returns the alert of the script's `result`, nil when it is not `{was favorited, artist, name}`.
  public static func message(result: [Any?]) -> String? {
    guard result.count == 3, let wasFavorited = result[0] as? Bool else {
      return nil
    }
    let track = [result[2], result[1]].compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: "\n")
    return (wasFavorited ? "★ Already a favorite" : "★ Favorited") + (track.isEmpty ? "" : "\n" + track)
  }
}
