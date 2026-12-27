import Foundation

/// What the watch app asks the iPhone app over WatchConnectivity (`WatchRelay`, `PhoneLink`), and the reply's key.
enum WatchMessage {
  static let actionKey = "action"
  static let resultKey = "result"
  /// Pauses every machine's media, else, when nothing played, resumes on the one that paused last.
  static let playPause = "playpause"
  /// Locks the screen of every Mac of the mesh.
  static let lockAll = "lock"
}
