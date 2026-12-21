import AppKit
import NailgunCore
import NailgunKit

/// Music, scripted with Apple Events on a serial background queue so the main thread never waits on them.
/// Nothing is sent to an app that is not running, so it is never launched.
struct PlayerApp {
  static let music = PlayerApp(name: "Music", bundleID: "com.apple.Music")

  /// Serial queue of every Apple Event of the players, Brave having its own in `MediaController`.
  static let queue = DispatchQueue(label: "nailgun.audio.apple-events", qos: .userInitiated)

  let name: String
  let bundleID: String

  /// Whether the app is running, to call on the main thread.
  var isRunning: Bool {
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first != nil
  }

  /// Returns whether the app is running and playing, blocking: call on `queue`.
  func isPlayingBlocking() -> Bool {
    do {
      return (try AppleScript.run("tell application \"\(name)\" to return player state is playing") as? Bool) ?? false
    } catch {
      Output.log("\(name) player state failed: \(error)", level: "warning", logger: "audio")
      return false
    }
  }

  /// Sends `verb`, e.g. `pause`, `play`, `next track`, blocking: call on `queue`.
  func sendBlocking(_ verb: String) {
    do {
      try AppleScript.run("tell application \"\(name)\" to \(verb)")
    } catch {
      Output.log("\(name) \(verb) failed: \(error)", level: "warning", logger: "audio")
    }
  }

  /// Sends `verb` in the background when the app is running.
  func send(_ verb: String, completion: (() -> Void)? = nil) {
    guard isRunning else {
      completion?()
      return
    }
    Self.queue.async {
      sendBlocking(verb)
      if let completion {
        DispatchQueue.main.async(execute: completion)
      }
    }
  }

  /// Plays, even when the app is not running.
  func play() {
    Self.queue.async { sendBlocking("play") }
  }

  /// Favorites the current track and calls `completion` on the main thread with the alert to show, nil when there is
  /// no current track. Never launches the app.
  func favoriteCurrentTrack(completion: @escaping (String?) -> Void) {
    guard isRunning else {
      completion(nil)
      return
    }
    Self.queue.async {
      var message: String?
      do {
        message = (try AppleScript.run(MusicFavorite.script(app: name)) as? [Any?]).flatMap(MusicFavorite.message)
      } catch {
        Output.log("\(name) favorite failed: \(error)", level: "warning", logger: "audio")
      }
      DispatchQueue.main.async { completion(message) }
    }
  }

  /// Calls `completion` on the main thread with the artist, album and name of the current track, nil when none.
  func currentTrack(completion: @escaping ([String]?) -> Void) {
    guard isRunning else {
      completion(nil)
      return
    }
    Self.queue.async {
      let result = try? AppleScript.run(
        "tell application \"\(name)\" to return {artist of current track, album of current track, name of current track}"
      )
      let track = (result as? [Any])?.map { AppleScript.string($0) }
      DispatchQueue.main.async { completion(track) }
    }
  }
}
