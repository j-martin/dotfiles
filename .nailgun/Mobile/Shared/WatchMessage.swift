import Foundation

/// What the watch app asks the iPhone app over WatchConnectivity (`WatchRelay`, `PhoneLink`), and the reply's key.
enum WatchMessage {
  static let actionKey = "action"
  static let resultKey = "result"
  /// Pauses every machine's media.
  static let pause = "pause"
  /// Resumes the media on the machine that paused last.
  static let play = "play"
  /// Locks the screen of every Mac of the mesh.
  static let lockAll = "lock"
}
