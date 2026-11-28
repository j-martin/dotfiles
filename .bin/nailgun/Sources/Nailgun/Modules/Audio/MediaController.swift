import AppKit
import NailgunCore

/// Pauses and resumes the media playing across apps: macOS Now Playing (through
/// `media-control`), Music, Spotify and every Brave tab, since the Now Playing session only controls the most recent
/// player. Every subprocess and Apple Event runs on a background queue.
final class MediaController {
  private static let braveName = "Brave Browser"

  private let log: (String, String) -> Void
  private var lastPaused: [MediaSource] = []
  private var lastPauseID = ""
  private var statusAlert: Alert?
  private var mediaKeyTap: CFMachPort?

  /// - Parameter log: Logs a message at a level under the `media` logger.
  init(log: @escaping (String, String) -> Void) {
    self.log = log
  }

  /// Intercepts the play/pause media key to run `toggle` instead.
  func start() {
    let callback: CGEventTapCallBack = { _, type, event, info in
      guard let info else {
        return Unmanaged.passUnretained(event)
      }
      let controller = Unmanaged<MediaController>.fromOpaque(info).takeUnretainedValue()
      return controller.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
    }
    let mask = CGEventMask(1 << 14)
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      log("Could not tap the play/pause media key, Accessibility is not granted", "warning")
      return
    }
    mediaKeyTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  /// Returns whether `event` is the play/pause key, to swallow it, running `toggle` on a key down.
  private func handle(type: CGEventType, event: CGEvent) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let mediaKeyTap {
        CGEvent.tapEnable(tap: mediaKeyTap, enable: true)
      }
      return false
    }
    guard let systemEvent = NSEvent(cgEvent: event), systemEvent.subtype.rawValue == 8 else {
      return false
    }
    let data = systemEvent.data1
    let keyCode = (data & 0xFFFF_0000) >> 16
    guard keyCode == 16 else {
      return false
    }
    let isDown = ((data & 0xFF00) >> 8) == 0xA
    let isRepeat = (data & 0x1) != 0
    if isDown && !isRepeat {
      DispatchQueue.main.async { [weak self] in self?.toggle() }
    }
    return true
  }

  /// Shows `message`, replacing the previous status alert.
  private func showStatus(_ message: String) {
    statusAlert?.close()
    statusAlert = Alert.show(message)
  }

  /// Shows an alert, then pauses everything playing, or resumes what the last pause paused when nothing was playing.
  func toggle() {
    showStatus("Pausing...")
    pauseAll { [weak self] paused, current in
      guard let self, paused.isEmpty else {
        return
      }
      self.resume(MediaPlayback.resumeChoice(self.lastPaused), current: current)
    }
  }

  /// Pauses every Brave tab, the Now Playing session, Music and Spotify, remembers what was paused, then calls
  /// `completion` on the main thread with it and the Now Playing session from before the pause.
  func pauseAll(completion: (([MediaSource], NowPlaying?) -> Void)? = nil) {
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    let nativePlayers = [PlayerApp.music, PlayerApp.spotify].filter(\.isRunning)
    let pauseID = String(Int(Date().timeIntervalSince1970 * 1000))
    PlayerApp.queue.async { [weak self] in
      guard let self else {
        return
      }
      let current = self.nowPlaying()
      let brave = braveRunning ? self.runInBrave(MediaPlayback.pauseScript(id: pauseID)) : nil
      var paused: [MediaSource] = []
      if let brave, brave > 0 {
        paused.append(.brave)
      }
      if MediaPlayback.shouldPauseNowPlaying(current, braveWasReachable: brave != nil) {
        self.mediaControl("pause")
        paused.append(.nowPlaying)
      }
      for player in nativePlayers where player.isPlayingBlocking() {
        player.sendBlocking("pause")
        paused.append(player.bundleID == PlayerApp.music.bundleID ? .music : .spotify)
      }
      DispatchQueue.main.async {
        if !paused.isEmpty {
          self.lastPaused = paused
          self.lastPauseID = pauseID
          self.log("Paused: " + paused.map(\.rawValue).joined(separator: ", "), "info")
          self.showStatus("All Paused")
        }
        completion?(paused, current)
      }
    }
  }

  private func resume(_ source: MediaSource?, current: NowPlaying?) {
    let source = MediaPlayback.sourceToResume(source, current: current)
    switch source {
    case .music: PlayerApp.music.play()
    case .spotify: PlayerApp.spotify.play()
    case .brave:
      let script = MediaPlayback.playScript(id: lastPauseID)
      PlayerApp.queue.async { [weak self] in _ = self?.runInBrave(script) }
    case .nowPlaying:
      PlayerApp.queue.async { [weak self] in self?.mediaControl("play") }
    }
    showStatus("Play: " + source.displayName)
  }

  /// Returns the Now Playing session, blocking: call on `PlayerApp.queue`.
  private func nowPlaying() -> NowPlaying? {
    guard let output = mediaControl("get") else {
      return nil
    }
    return MediaPlayback.decodeNowPlaying(output)
  }

  @discardableResult
  private func mediaControl(_ command: String) -> Data? {
    do {
      return try Shell.run("media-control", [command])
    } catch {
      log("media-control \(command) failed: \(error)", "error")
      return nil
    }
  }

  /// Runs `script` in every Brave tab, returning the number it returned, or nil when Brave refuses JavaScript from Apple
  /// Events. Blocking: call on `PlayerApp.queue`.
  private func runInBrave(_ script: String) -> Int? {
    do {
      let result = try AppsCommand.runJavaScript(app: Self.braveName, source: script)
      if let error = result["error"] as? String, error.contains("turned off") {
        DispatchQueue.main.async {
          Alert.show("Enable Brave: View > Developer > Allow JavaScript from Apple Events")
        }
        return nil
      }
      return result["count"] as? Int ?? 0
    } catch {
      log("Brave media failed: \(error)", "warning")
      return nil
    }
  }
}
