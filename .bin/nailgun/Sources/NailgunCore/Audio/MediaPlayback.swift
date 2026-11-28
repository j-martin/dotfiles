import Foundation

/// A paused player: `nowPlaying` is any other app paused through the Now Playing session.
public enum MediaSource: String, Sendable, CaseIterable {
  case music, spotify, brave, nowPlaying

  /// Name shown in the alert when it is resumed.
  public var displayName: String {
    switch self {
    case .music: return "Music"
    case .spotify: return "Spotify"
    case .brave: return "Brave"
    case .nowPlaying: return "Now Playing"
    }
  }
}

/// The Now Playing session printed by `media-control get`.
public struct NowPlaying: Decodable, Equatable, Sendable {
  public var playing: Bool?
  public var bundleIdentifier: String?
  public var title: String?

  public init(playing: Bool? = nil, bundleIdentifier: String? = nil, title: String? = nil) {
    self.playing = playing
    self.bundleIdentifier = bundleIdentifier
    self.title = title
  }
}

/// The pure decisions of the media controller: what to pause, what to resume.
public enum MediaPlayback {
  public static let braveBundleID = "com.brave.Browser"
  public static let nativeBundleIDs: [String: MediaSource] = [
    "com.apple.Music": .music, "com.spotify.client": .spotify,
  ]

  private static let resumePriority: [MediaSource] = [.nowPlaying, .brave, .spotify, .music]

  /// Returns the player to resume from those paused by the last pause: the only one, or with several, the first one
  /// that is not Music by priority. Returns nil when nothing was paused.
  public static func resumeChoice(_ paused: [MediaSource]) -> MediaSource? {
    return resumePriority.first { paused.contains($0) }
  }

  /// Decodes the JSON printed by `media-control get`, nil when it is not an object, e.g. `null` when nothing plays.
  public static func decodeNowPlaying(_ output: Data) -> NowPlaying? {
    return try? JSONDecoder().decode(NowPlaying.self, from: output)
  }

  /// Whether the Now Playing session must be paused through `media-control`: it is playing and its app is neither
  /// Music or Spotify, paused natively, nor Brave when its tabs were paused.
  public static func shouldPauseNowPlaying(_ current: NowPlaying?, braveWasReachable: Bool) -> Bool {
    guard let current, current.playing == true else {
      return false
    }
    let bundleID = current.bundleIdentifier
    if let bundleID, nativeBundleIDs[bundleID] != nil {
      return false
    }
    return !(bundleID == braveBundleID && braveWasReachable)
  }

  /// Returns `source`, or without one the Now Playing session when it has an app, Music otherwise.
  public static func sourceToResume(_ source: MediaSource?, current: NowPlaying?) -> MediaSource {
    if let source {
      return source
    }
    return current?.bundleIdentifier != nil ? .nowPlaying : .music
  }

  /// JavaScript pausing the playing media of a page, marking them with `id` so a resume only plays those. Returns
  /// how many it paused.
  public static func pauseScript(id: String) -> String {
    return """
      (function () {
        var count = 0;
        document.querySelectorAll('video, audio').forEach(function (media) {
          if (!media.paused) { media.pause(); media.dataset.nailgunPaused = '\(id)'; count++; }
        });
        return count;
      })()
      """
  }

  /// JavaScript playing the media paused with `id`. Returns how many it played.
  public static func playScript(id: String) -> String {
    return """
      (function () {
        var count = 0;
        document.querySelectorAll('video, audio').forEach(function (media) {
          if (media.dataset.nailgunPaused === '\(id)') { media.play(); count++; }
        });
        return count;
      })()
      """
  }
}
