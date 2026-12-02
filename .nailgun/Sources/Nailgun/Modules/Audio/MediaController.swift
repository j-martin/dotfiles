import AppKit
import NailgunCore

/// Pauses and resumes the media playing across apps: macOS Now Playing (through
/// `media-control`), Music and every Brave tab, since the Now Playing session only controls the most recent
/// player. Also keeps only one player playing, following Music's notifications and `media-control stream`. Every
/// subprocess and Apple Event runs on a background queue.
final class MediaController {
  private static let braveName = "Brave Browser"
  /// Seconds before restarting `media-control stream` when it exits.
  private static let streamRestartSeconds: TimeInterval = 30

  private let log: (String, String) -> Void
  private var lastPaused: [MediaSource] = []
  private var lastPauseID = ""
  private var statusAlert: Alert?
  private var mediaKeyTap: CFMachPort?
  private var nowPlayingStream: Process?
  private var playersState = PlayersState(music: false)

  /// - Parameter log: Logs a message at a level under the `media` logger.
  init(log: @escaping (String, String) -> Void) {
    self.log = log
  }

  /// Intercepts the play/pause media key to run `toggle` instead, and keeps only one player playing, see
  /// `watchPlayers`.
  func start() {
    watchPlayers()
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

  /// Pauses Music, then every Brave tab and the Now Playing session, remembers what was paused, then calls
  /// `completion` on the main thread with it and the Now Playing session from before the pause.
  func pauseAll(completion: (([MediaSource], NowPlaying?) -> Void)? = nil) {
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    let nativePlayers = [PlayerApp.music].filter(\.isRunning)
    let pauseID = String(Int(Date().timeIntervalSince1970 * 1000))
    PlayerApp.queue.async { [weak self] in
      guard let self else {
        return
      }
      var paused: [MediaSource] = []
      // Music first, as asking Brave's tabs and the Now Playing session takes a while.
      for player in nativePlayers where player.isPlayingBlocking() {
        player.sendBlocking("pause")
        paused.append(.music)
      }
      let current = self.nowPlaying()
      let brave = braveRunning ? self.runInBrave(MediaPlayback.pauseScript(id: pauseID)) : nil
      if let brave, brave > 0 {
        paused.append(.brave)
      }
      if MediaPlayback.shouldPauseNowPlaying(current, braveWasReachable: brave != nil) {
        self.mediaControl("pause")
        paused.append(.nowPlaying)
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

  /// Follows whether Music plays, with its `com.apple.Music.playerInfo` notifications, and the Now Playing session,
  /// with `media-control stream`, to keep only one player playing, see `playersChanged`.
  private func watchPlayers() {
    DistributedNotificationCenter.default().addObserver(
      forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
    ) { [weak self] notification in
      guard let self else {
        return
      }
      let state = notification.userInfo?["Player State"] as? String
      self.playersChanged(PlayersState(music: state == "Playing", nowPlaying: self.playersState.nowPlaying))
    }
    if PlayerApp.music.isRunning {
      PlayerApp.queue.async { [weak self] in
        let playing = PlayerApp.music.isPlayingBlocking()
        DispatchQueue.main.async {
          guard let self else {
            return
          }
          self.playersChanged(PlayersState(music: playing, nowPlaying: self.playersState.nowPlaying))
        }
      }
    }
    startNowPlayingStream()
  }

  /// Starts `media-control stream`, restarted when it exits.
  private func startNowPlayingStream() {
    do {
      nowPlayingStream = try Shell.stream(
        "media-control", ["stream", "--no-diff", "--no-artwork"],
        onLine: { [weak self] line in
          guard let self, let current = MediaPlayback.decodeStreamLine(line) else {
            return
          }
          let app = current.playing == true ? current.bundleIdentifier : nil
          self.playersChanged(PlayersState(music: self.playersState.music, nowPlaying: app))
        },
        onExit: { [weak self] status, errors in
          self?.nowPlayingStreamExited("exited with \(status): \(errors)")
        })
    } catch {
      nowPlayingStreamExited("failed: \(error)")
    }
  }

  private func nowPlayingStreamExited(_ reason: String) {
    log("media-control stream \(reason), restarting in \(Int(Self.streamRestartSeconds))s", "warning")
    nowPlayingStream = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.streamRestartSeconds) { [weak self] in
      self?.startNowPlayingStream()
    }
  }

  /// Keeps only one player playing when `state` changed, see `keepOnePlayer`.
  private func playersChanged(_ state: PlayersState) {
    guard state != playersState else {
      return
    }
    playersState = state
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    PlayerApp.queue.async { [weak self] in
      guard let self else {
        return
      }
      self.keepOnePlayer(self.playingPlayers(state, braveRunning: braveRunning), state: state)
    }
  }

  /// Returns the players playing in `state`, checking the Brave tabs when Brave is not the Now Playing app and another
  /// player plays. Blocking: call on `PlayerApp.queue`.
  private func playingPlayers(_ state: PlayersState, braveRunning: Bool) -> [MediaSource] {
    let recent = state.nowPlaying.map { MediaPlayback.sourceOf(bundleID: $0) }
    var playing: [MediaSource] = []
    if state.music {
      playing.append(.music)
    }
    if let recent, recent != .music {
      playing.append(recent)
    }
    if recent != .brave && !playing.isEmpty && braveRunning,
      let count = runInBrave(MediaPlayback.playingScript), count > 0
    {
      playing.append(.brave)
    }
    return playing
  }

  /// Pauses every player in `playing` but the one returned by `MediaPlayback.keepChoice`. Blocking: call on
  /// `PlayerApp.queue`.
  private func keepOnePlayer(_ playing: [MediaSource], state: PlayersState) {
    guard playing.count > 1 else {
      return
    }
    let recent = state.nowPlaying.map { MediaPlayback.sourceOf(bundleID: $0) }
    let keep = MediaPlayback.keepChoice(playing, recent: recent)
    let paused = playing.filter { $0 != keep }
    for source in paused {
      switch source {
      case .music: PlayerApp.music.sendBlocking("pause")
      case .brave: _ = runInBrave(MediaPlayback.pauseScript(id: String(Int(Date().timeIntervalSince1970 * 1000))))
      case .nowPlaying: mediaControl("pause")
      }
    }
    DispatchQueue.main.async { [weak self] in
      self?.log(
        "Playing: " + playing.map(\.rawValue).joined(separator: ", ") + ", kept: " + (keep?.rawValue ?? "none"),
        "info")
      self?.showStatus("Paused: " + paused.map(\.displayName).joined(separator: ", "))
    }
  }

  private func resume(_ source: MediaSource?, current: NowPlaying?) {
    let source = MediaPlayback.sourceToResume(source, current: current)
    switch source {
    case .music: PlayerApp.music.play()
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
