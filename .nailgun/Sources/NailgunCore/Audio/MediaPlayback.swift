import Foundation

/// A paused player: `nowPlaying` is any other app paused through the Now Playing session.
public enum MediaSource: String, Sendable, CaseIterable {
  case music, brave, nowPlaying

  /// Name shown in the alert when it is resumed.
  public var displayName: String {
    switch self {
    case .music: return "Music"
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

/// What the players watcher follows: whether Music plays, and the app of the Now Playing session when it plays.
public struct PlayersState: Equatable, Sendable {
  public var music: Bool
  public var nowPlaying: String?

  public init(music: Bool, nowPlaying: String? = nil) {
    self.music = music
    self.nowPlaying = nowPlaying
  }
}

/// The pure decisions of the media controller: what to pause, what to resume.
public enum MediaPlayback {
  public static let braveBundleID = "com.brave.Browser"
  public static let nativeBundleIDs: [String: MediaSource] = ["com.apple.Music": .music]

  private static let resumePriority: [MediaSource] = [.nowPlaying, .brave, .music]

  /// Returns the player to resume from those paused by the last pause: the only one, or with several, the first one
  /// that is not Music by priority. Returns nil when nothing was paused.
  public static func resumeChoice(_ paused: [MediaSource]) -> MediaSource? {
    return resumePriority.first { paused.contains($0) }
  }

  /// Returns the players paused by the last pause in the order of `resumeChoice`, the one it resumes first, to pick
  /// the one to resume.
  public static func resumeOptions(_ paused: [MediaSource]) -> [MediaSource] {
    return resumePriority.filter { paused.contains($0) }
  }

  /// Whether the play/pause key can resume Music at once, without first pausing every player: the last pause paused
  /// Music only and the players watcher sees nothing playing.
  public static func resumesMusicAtOnce(lastPaused: [MediaSource], state: PlayersState) -> Bool {
    return lastPaused == [.music] && !state.music && state.nowPlaying == nil
  }

  /// Returns the player of the Now Playing session of the app `bundleID`: Music, Brave, or any other app.
  public static func sourceOf(bundleID: String) -> MediaSource {
    if bundleID == braveBundleID {
      return .brave
    }
    return nativeBundleIDs[bundleID] ?? .nowPlaying
  }

  /// Returns the player to keep playing from those `playing`: the one started last, `recent`, unless it is Music
  /// while another one plays, otherwise the first one by priority, which puts Music last.
  public static func keepChoice(_ playing: [MediaSource], recent: MediaSource?) -> MediaSource? {
    if let recent, recent != .music, playing.contains(recent) {
      return recent
    }
    return resumeChoice(playing)
  }

  /// Decodes the JSON printed by `media-control get`, nil when it is not an object, e.g. `null` when nothing plays.
  public static func decodeNowPlaying(_ output: Data) -> NowPlaying? {
    return try? JSONDecoder().decode(NowPlaying.self, from: output)
  }

  /// Decodes a line printed by `media-control stream --no-diff`, nil when it is not an update of the Now Playing
  /// session. An empty session, without app, means nothing plays.
  public static func decodeStreamLine(_ line: String) -> NowPlaying? {
    struct Update: Decodable {
      var type: String
      var payload: NowPlaying
    }
    guard let update = try? JSONDecoder().decode(Update.self, from: Data(line.utf8)), update.type == "data" else {
      return nil
    }
    return update.payload
  }

  /// Whether the Now Playing session must be paused through `media-control`: it is playing and its app is neither
  /// Music, paused natively, nor Brave when its tabs paused some media (`bravePaused`, nil when Brave did not answer).
  /// Brave answering with none paused still leaves it playing, e.g. a video embedded from another site, out of the
  /// tabs' scripts' reach: then its Now Playing session is paused.
  public static func shouldPauseNowPlaying(_ current: NowPlaying?, bravePaused: Int?) -> Bool {
    guard let current, current.playing == true else {
      return false
    }
    let bundleID = current.bundleIdentifier
    if let bundleID, nativeBundleIDs[bundleID] != nil {
      return false
    }
    return !(bundleID == braveBundleID && (bravePaused ?? 0) > 0)
  }

  /// Returns `source`, or without one the Now Playing session when it has an app, Music otherwise.
  public static func sourceToResume(_ source: MediaSource?, current: NowPlaying?) -> MediaSource {
    if let source {
      return source
    }
    return current?.bundleIdentifier != nil ? .nowPlaying : .music
  }

  /// The Brave tabs to script: none, those whose title has the media's, or every one.
  public enum BraveTarget: Equatable, Sendable {
    case skip
    case title(String)
    case every
  }

  /// Returns the Brave tabs to script from the media `sessions` (`nailgun apps media list`): none when Brave's session
  /// is paused or missing, the tabs titled after its media when it plays, every tab when the sessions are unknown.
  public static func braveTarget(_ sessions: [MediaSession]?) -> BraveTarget {
    guard let sessions else {
      return .every
    }
    guard let session = sessions.first(where: { $0.bundleIdentifier == braveBundleID }), session.playing else {
      return .skip
    }
    guard let title = session.title, !title.isEmpty else {
      return .every
    }
    return .title(title)
  }

  /// Returns the `tabs` of `target`, every tab when none has its title, e.g. a page that titles itself otherwise.
  public static func tabs(_ tabs: [BrowserTab], for target: BraveTarget) -> [BrowserTab] {
    switch target {
    case .skip:
      return []
    case .every:
      return tabs
    case .title(let title):
      let matching = tabs.filter { $0.title.contains(title) }
      return matching.isEmpty ? tabs : matching
    }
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

  /// JavaScript counting the playing media of a page.
  public static let playingScript = """
    (function () {
      var count = 0;
      document.querySelectorAll('video, audio').forEach(function (media) {
        if (!media.paused) { count++; }
      });
      return count;
    })()
    """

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
