import AVFoundation

/// Pauses the other apps' audio on the device, only while the app runs: an active audio session that does not mix
/// interrupts them, and ending it tells them they may play again, which Music, Podcasts and most players do.
@MainActor
final class DeviceMedia {
  /// When the last pause paused something, nil once resumed.
  private(set) var pausedAt: Date?
  /// Whether `holdPause` holds a pause, to end it on `releaseHoldPause` only when it paused something.
  private var holding = false
  /// Logs a message at a level, e.g. `info`.
  var log: (String, String) -> Void = { _, _ in }

  /// Pauses what other apps play, returning whether something played.
  @discardableResult
  func pause() -> Bool {
    let session = AVAudioSession.sharedInstance()
    guard session.isOtherAudioPlaying else {
      return false
    }
    do {
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
      pausedAt = Date()
      log("Paused the audio of the other apps", "info")
      return true
    } catch {
      log("Could not pause the other apps: \(error)", "error")
      return false
    }
  }

  /// Lets the apps the last pause paused play again, returning false when it paused nothing.
  @discardableResult
  func resume() -> Bool {
    guard pausedAt != nil else {
      return false
    }
    pausedAt = nil
    do {
      try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      log("Let the other apps play again", "info")
    } catch {
      log("Could not let the other apps play again: \(error)", "error")
    }
    return true
  }

  /// Pauses until `releaseHoldPause`, e.g. while a Mac dictates.
  func holdPause() {
    holding = pause()
  }

  /// Ends the pause of `holdPause`.
  func releaseHoldPause() {
    if holding {
      resume()
    }
    holding = false
  }
}
