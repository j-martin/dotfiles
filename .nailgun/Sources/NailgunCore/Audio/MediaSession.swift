import Foundation

/// A media session of the Mac, as `nailgun apps media list` prints them: an app with a Now Playing session, playing
/// or paused, whether or not it is the active one.
public struct MediaSession: Codable, Equatable, Sendable {
  public var bundleIdentifier: String?
  public var processIdentifier: Int?
  public var displayName: String?
  public var title: String?
  public var artist: String?
  public var album: String?
  public var playbackRate: Double?
  public var elapsedTime: Double?
  public var duration: Double?

  public init(
    bundleIdentifier: String? = nil, processIdentifier: Int? = nil, displayName: String? = nil, title: String? = nil,
    artist: String? = nil, album: String? = nil, playbackRate: Double? = nil, elapsedTime: Double? = nil,
    duration: Double? = nil
  ) {
    self.bundleIdentifier = bundleIdentifier
    self.processIdentifier = processIdentifier
    self.displayName = displayName
    self.title = title
    self.artist = artist
    self.album = album
    self.playbackRate = playbackRate
    self.elapsedTime = elapsedTime
    self.duration = duration
  }

  /// Whether it plays: a session paused has a playback rate of 0.
  public var playing: Bool {
    return (playbackRate ?? 0) > 0
  }

  /// One line: whether it plays, its app, then its title and artist when it has them.
  public var line: String {
    let app = displayName ?? bundleIdentifier ?? "Unknown app"
    let media = [title, artist].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " — ")
    return (playing ? "▶ " : "⏸ ") + (media.isEmpty ? app : "\(app): \(media)")
  }

  /// Decodes the JSON array the media sessions helper prints.
  public static func parse(_ data: Data) throws -> [MediaSession] {
    return try JSONDecoder().decode([MediaSession].self, from: data)
  }
}
