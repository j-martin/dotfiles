import Foundation

/// Favoriting the current song: Music's current track, else the song of the Brave tab playing (Spotify, YouTube Music
/// or YouTube), with the scripts and the alert it shows.
public enum MusicFavorite {
  /// What `braveScript` returns for a tab whose song was already a favorite; a song favorited counts 1.
  public static let braveAlreadyFavorite = 1000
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

  /// JavaScript liking the song of a playing Spotify, YouTube Music or YouTube tab, returning 1 when it liked it,
  /// `braveAlreadyFavorite` when it was already liked, 0 when the tab plays nothing it knows.
  public static let braveScript = """
    (function () {
      var host = location.hostname;
      var playing = Array.prototype.some.call(document.querySelectorAll('video, audio'), function (media) {
        return !media.paused;
      });
      var button = null;
      var pressed = function (b) { return b.getAttribute('aria-pressed') === 'true'; };
      if (host === 'open.spotify.com') {
        playing = !!document.querySelector('[data-testid="control-button-playpause"][aria-label="Pause"]');
        button = document.querySelector('[data-testid="now-playing-widget"] [data-testid="add-button"]');
        pressed = function (b) { return b.getAttribute('aria-checked') === 'true'; };
      } else if (host === 'music.youtube.com') {
        button = document.querySelector('ytmusic-player-bar #button-shape-like button');
      } else if (host === 'www.youtube.com') {
        button = document.querySelector('ytd-watch-metadata like-button-view-model button');
      }
      if (!playing || !button) { return 0; }
      if (pressed(button)) { return \(braveAlreadyFavorite); }
      button.click();
      return 1;
    })()
    """

  /// Returns the alert of `braveScript`'s summed `count` over the Brave tabs, nil when no tab played a song it knows.
  public static func braveMessage(count: Int) -> String? {
    if count % braveAlreadyFavorite > 0 {
      return "★ Liked in Brave"
    }
    return count > 0 ? "★ Already liked in Brave" : nil
  }
}
