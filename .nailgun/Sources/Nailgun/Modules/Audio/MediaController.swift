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

  /// Serial queue of the Brave tabs and the Now Playing session, which can take seconds, so Music's Apple Events on
  /// `PlayerApp.queue` never wait on them.
  private static let braveQueue = DispatchQueue(label: "nailgun.audio.brave", qos: .userInitiated)
  /// Seconds each Brave tab has to run a script, a hung tab blocking the Apple Event otherwise.
  private static let braveTabTimeout = 2
  /// Seconds a pause waits for Brave and the Now Playing session before going on with Music only.
  private static let braveDeadline = 3.0

  private let log: (String, String) -> Void
  private var lastPaused: [MediaSource] = []
  private var lastPauseID = ""
  private var statusAlert: Alert?
  private var mediaKeyTap: CFMachPort?
  private var nowPlayingStream: Process?
  private var playersState = PlayersState(music: false)
  /// Jobs queued on `braveQueue` and not done, so a hung Brave does not pile them up.
  private var braveJobs = 0
  private var holdKeyTap: CFMachPort?
  private var holdKeys = HoldKeys()
  /// The key that paused the players, see `pauseWhileHeld`.
  private var heldKey: Int64?
  /// When the held key pauses and resumes: held, or tapped twice to stay paused until pressed again or Escape.
  private var holdLatch = HoldKeyLatch()
  /// Whether the pause of the held key is still going, and whether to resume once it is done.
  private var holdPausing = false
  private var resumeAfterHoldPause = false
  /// What the held key paused, and the Now Playing session before, once the pause is done.
  private var heldPause: (paused: [MediaSource], current: NowPlaying?)?
  private static let escapeKeyCode: Int64 = 53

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

  /// Pauses what plays while one of `keys` is held, e.g. F3 held for a dictation, or F4 while MacParakeet runs, and
  /// resumes it on release; tapped twice, as Granola does to keep listening, it stays paused until the
  /// key is pressed again or Escape is (see `HoldKeyLatch`). The keys still go to the apps: the tap only listens. It
  /// sits first at the HID level, since Granola's dictation helper swallows F3 there, before any session-level tap
  /// sees it.
  func pauseWhileHeld(keys: HoldKeys) {
    holdKeys = keys
    guard holdKeyTap == nil, !keys.all.isEmpty else {
      return
    }
    let callback: CGEventTapCallBack = { _, type, event, info in
      guard let info else {
        return Unmanaged.passUnretained(event)
      }
      let controller = Unmanaged<MediaController>.fromOpaque(info).takeUnretainedValue()
      controller.handleHoldKey(type: type, event: event)
      return Unmanaged.passUnretained(event)
    }
    let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue))
    guard
      let tap = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      log("Could not tap the keys that pause while held, Accessibility is not granted", "warning")
      return
    }
    holdKeyTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  private func handleHoldKey(type: CGEventType, event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let holdKeyTap {
        CGEvent.tapEnable(tap: holdKeyTap, enable: true)
      }
      return
    }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
      return
    }
    if keyCode == Self.escapeKeyCode, type == .keyDown {
      DispatchQueue.main.async { [weak self] in
        guard let self else {
          return
        }
        self.apply(self.holdLatch.escape())
      }
      return
    }
    let isDown = type == .keyDown
    // A release always counts, so a key held while its app quits still resumes.
    let pauses =
      isDown
      ? holdKeys.pauses(keyCode) { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
      : holdKeys.all.contains(keyCode)
    guard pauses else {
      return
    }
    DispatchQueue.main.async { [weak self] in
      if isDown {
        self?.holdKeyDown(keyCode)
      } else {
        self?.holdKeyUp(keyCode)
      }
    }
  }

  private func holdKeyDown(_ keyCode: Int64) {
    guard heldKey == nil || heldKey == keyCode else {
      return
    }
    heldKey = keyCode
    apply(holdLatch.down(at: Date()))
    if holdLatch.latched {
      log("Key \(keyCode) tapped twice: paused until pressed again or Escape", "debug")
    }
  }

  private func holdKeyUp(_ keyCode: Int64) {
    // The press ending a double tap's pause already let the key go, its release still goes to the latch.
    guard heldKey == nil || heldKey == keyCode else {
      return
    }
    let action = holdLatch.up(at: Date())
    apply(action)
    if action == .none {
      DispatchQueue.main.asyncAfter(deadline: .now() + holdLatch.window + 0.05) { [weak self] in
        guard let self else {
          return
        }
        self.apply(self.holdLatch.tapExpired(at: Date()))
      }
    }
  }

  /// Pauses or resumes the players as the held key's latch says, a resume waiting for a pause still going.
  private func apply(_ action: HoldKeyLatch.Action) {
    switch action {
    case .pause:
      log("Key \(heldKey ?? 0) held, pausing", "debug")
      heldPause = nil
      holdPausing = true
      resumeAfterHoldPause = false
      pauseAll { [weak self] paused, current in
        guard let self else {
          return
        }
        self.holdPausing = false
        self.heldPause = (paused, current)
        if self.resumeAfterHoldPause {
          self.endHold()
        }
      }
    case .resume:
      if holdPausing {
        resumeAfterHoldPause = true
      } else {
        endHold()
      }
    case .none:
      break
    }
  }

  /// Resumes what the held key paused, once its pause is done.
  private func endHold() {
    if let heldPause, !heldPause.paused.isEmpty {
      resume(MediaPlayback.resumeChoice(heldPause.paused), current: heldPause.current)
    }
    heldKey = nil
    heldPause = nil
    resumeAfterHoldPause = false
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
  /// Resumes Music at once when it was the only one paused and nothing plays, as pausing first takes seconds.
  func toggle() {
    if MediaPlayback.resumesMusicAtOnce(lastPaused: lastPaused, state: playersState) {
      resume(.music, current: nil)
      return
    }
    showStatus("Pausing...")
    pauseAll { [weak self] paused, current in
      guard let self, paused.isEmpty else {
        return
      }
      self.resume(MediaPlayback.resumeChoice(self.lastPaused), current: current)
    }
  }

  /// Pauses Music, then every Brave tab and the Now Playing session, remembers what was paused, then calls
  /// `completion` on the main thread with it and the Now Playing session from before the pause. When Brave or the Now
  /// Playing session is still busy, or does not answer within `braveDeadline` seconds, e.g. a hung Brave tab blocking
  /// its scripting, `completion` gets Music only.
  func pauseAll(completion: (([MediaSource], NowPlaying?) -> Void)? = nil) {
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    let nativePlayers = [PlayerApp.music].filter(\.isRunning)
    let pauseID = String(Int(Date().timeIntervalSince1970 * 1000))
    PlayerApp.queue.async { [weak self] in
      var paused: [MediaSource] = []
      // Music first, on its own queue, as asking Brave's tabs and the Now Playing session takes a while.
      for player in nativePlayers where player.isPlayingBlocking() {
        player.sendBlocking("pause")
        paused.append(.music)
      }
      DispatchQueue.main.async {
        self?.pauseOthers(
          paused: paused, braveRunning: braveRunning, pauseID: pauseID, completion: completion)
      }
    }
  }

  /// Pauses every Brave tab and the Now Playing session after Music was, see `pauseAll`.
  private func pauseOthers(
    paused music: [MediaSource], braveRunning: Bool, pauseID: String,
    completion: (([MediaSource], NowPlaying?) -> Void)?
  ) {
    var finished = false
    let finish = { [weak self] (paused: [MediaSource], current: NowPlaying?) in
      guard let self, !finished else {
        return
      }
      finished = true
      if !paused.isEmpty {
        self.lastPaused = paused
        self.lastPauseID = pauseID
        self.log("Paused: " + paused.map(\.rawValue).joined(separator: ", "), "info")
        self.showStatus("All Paused")
      }
      completion?(paused, current)
    }
    guard braveJobs == 0 else {
      log("Brave or Now Playing still busy, only Music was paused", "warning")
      finish(music, nil)
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.braveDeadline) { [weak self] in
      if !finished {
        self?.log("Brave or Now Playing did not answer within \(Self.braveDeadline)s, a Brave tab may hang", "warning")
      }
      finish(music, nil)
    }
    onBraveQueue { [weak self] in
      guard let self else {
        return
      }
      var paused = music
      let current = self.nowPlaying()
      let brave = braveRunning ? self.runInBrave(MediaPlayback.pauseScript(id: pauseID)) : nil
      if let brave, brave > 0 {
        paused.append(.brave)
      }
      if MediaPlayback.shouldPauseNowPlaying(current, braveWasReachable: brave != nil) {
        self.mediaControl("pause")
        paused.append(.nowPlaying)
      }
      DispatchQueue.main.async { finish(paused, current) }
    }
  }

  /// Likes the song of the Brave tab playing one (Spotify, YouTube Music, YouTube), calling `completion` on the main
  /// thread with the alert to show, nil when no tab plays one or Brave is not running. Never launches Brave.
  func favoriteInBrave(completion: @escaping (String?) -> Void) {
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID).isEmpty else {
      completion(nil)
      return
    }
    onBraveQueue { [weak self] in
      let count = self?.runInBrave(MusicFavorite.braveScript) ?? 0
      DispatchQueue.main.async { completion(MusicFavorite.braveMessage(count: count)) }
    }
  }

  /// Runs `work` on `braveQueue`, counted in `braveJobs` until done. Call on the main thread.
  private func onBraveQueue(_ work: @escaping () -> Void) {
    braveJobs += 1
    Self.braveQueue.async { [weak self] in
      work()
      DispatchQueue.main.async { self?.braveJobs -= 1 }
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
    guard braveJobs == 0 else {
      log("Brave or Now Playing still busy, not checking which players play", "debug")
      return
    }
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    onBraveQueue { [weak self] in
      guard let self else {
        return
      }
      self.keepOnePlayer(self.playingPlayers(state, braveRunning: braveRunning), state: state)
    }
  }

  /// Returns the players playing in `state`, checking the Brave tabs when Brave is not the Now Playing app and another
  /// player plays. Blocking: call on `braveQueue`.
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

  /// Pauses every player in `playing` but the one returned by `MediaPlayback.keepChoice`, Music on its queue. Blocking:
  /// call on `braveQueue`.
  private func keepOnePlayer(_ playing: [MediaSource], state: PlayersState) {
    guard playing.count > 1 else {
      return
    }
    let recent = state.nowPlaying.map { MediaPlayback.sourceOf(bundleID: $0) }
    let keep = MediaPlayback.keepChoice(playing, recent: recent)
    let paused = playing.filter { $0 != keep }
    for source in paused {
      switch source {
      case .music: PlayerApp.queue.async { PlayerApp.music.sendBlocking("pause") }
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
      onBraveQueue { [weak self] in _ = self?.runInBrave(script) }
    case .nowPlaying:
      onBraveQueue { [weak self] in self?.mediaControl("play") }
    }
    showStatus("Play: " + source.displayName)
  }

  /// Returns the Now Playing session, blocking: call on `braveQueue`.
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
  /// Events, each tab having `braveTabTimeout` seconds. Blocking: call on `braveQueue`.
  private func runInBrave(_ script: String) -> Int? {
    do {
      let result = try AppsCommand.runJavaScript(
        app: Self.braveName, source: script, timeout: Self.braveTabTimeout)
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
