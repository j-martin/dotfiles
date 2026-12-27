import AppKit
import NailgunCore
import NailgunKit

/// Pauses and resumes the media playing across apps: macOS Now Playing (through
/// `media-control`), Music and the Brave tabs playing, found from the media sessions (`MediaSessions`), since the
/// Now Playing session only controls the most recent player. Also keeps only one player playing, following Music's notifications and `media-control stream`. Every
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
  /// How long a Brave tab that did not answer is skipped: asleep, it plays nothing, and each costs `braveTabTimeout`.
  private static let unresponsiveTabSeconds: TimeInterval = 600
  /// The URLs of the Brave tabs that did not answer, and when. Only used on `braveQueue`.
  private var unresponsiveTabs: [String: Date] = [:]
  /// The Brave tabs the last pause paused, so the resume only scripts those. Only used on `braveQueue`.
  private var pausedBraveTarget: MediaPlayback.BraveTarget = .every
  /// Whether listing the media sessions failed last time, to log it once. Only used on `braveQueue`.
  private var sessionsFailed = false
  /// Seconds a pause waits for Brave and the Now Playing session before going on with Music only.
  private static let braveDeadline = 3.0

  private let log: (String, String) -> Void
  private var lastPaused: [MediaSource] = []
  /// When the last pause paused something, nil once it was resumed, to tell the mesh what to resume (`resumable`).
  private var lastPausedAt: Date?
  /// Counts the pauses that paused something and the resumes, so a pause can tell none happened since, e.g. by hand;
  /// the holds while dictating are left out, as they put back what they paused.
  private(set) var changes = 0
  /// The Now Playing session the last pause paused, to tell what it was in the resume picker.
  private var lastNowPlaying: NowPlaying?
  private var lastPauseID = ""
  /// The last warning logged by `warnOnce`, until a pause reaches Brave and the Now Playing session again.
  private var lastWarning: String?
  private var statusAlert: Alert?
  /// Asks the other machines of the mesh to pause, calling back on the main thread with whether one paused something,
  /// so the play/pause key pauses there rather than resuming here; nil without a mesh.
  var pauseElsewhere: ((@escaping (Bool) -> Void) -> Void)?
  /// Resumes on the machine of the mesh that paused last when it is another one, calling back on the main thread with
  /// whether it did, so the play/pause key resumes here only otherwise; nil without a mesh.
  var resumeElsewhere: ((@escaping (Bool) -> Void) -> Void)?
  private var mediaKeyTap: CFMachPort?
  private var nowPlayingStream: Process?
  private var playersState = PlayersState(music: false)
  /// Jobs queued on `braveQueue` and not done, so a hung Brave does not pile them up.
  private var braveJobs = 0
  /// Whether the pause of `holdPause` is still going, and whether to resume once it is done.
  private var holdPausing = false
  private var resumeAfterHoldPause = false
  /// What `holdPause` paused, and the Now Playing session before, once the pause is done.
  private var heldPause: (paused: [MediaSource], current: NowPlaying?)?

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

  /// Pauses what plays until `releaseHoldPause`, e.g. while dictating.
  func holdPause() {
    guard !holdPausing, heldPause == nil else {
      return
    }
    log("Pausing until released", "debug")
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
  }

  /// Resumes what `holdPause` paused, once its pause is done.
  func releaseHoldPause() {
    if holdPausing {
      resumeAfterHoldPause = true
    } else {
      endHold()
    }
  }

  /// Resumes what `holdPause` paused.
  private func endHold() {
    if let heldPause, !heldPause.paused.isEmpty {
      resume(MediaPlayback.resumeChoice(heldPause.paused), current: heldPause.current, counted: false)
    }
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

  /// Pauses what plays on the other machines of the mesh, then here too when something paused there, else toggles
  /// here, see `toggleHere`.
  func toggle() {
    guard let pauseElsewhere else {
      toggleHere()
      return
    }
    pauseElsewhere { [weak self] paused in
      guard let self else {
        return
      }
      if paused {
        self.pauseAll()
      } else {
        self.toggleHere()
      }
    }
  }

  /// Shows an alert, then pauses everything playing, or, when nothing was playing, resumes on the machine of the mesh
  /// that paused last (`resumeElsewhere`), else here what the last pause paused: the player picked when it paused
  /// several, see `pickResume`. When the players watcher sees nothing playing, resumes without pausing first, which
  /// takes a while.
  private func toggleHere() {
    let watching = nowPlayingStream != nil
    if MediaPlayback.resumesAtOnce(lastPaused: lastPaused, state: playersState, watching: watching) {
      resumeElsewhereOr { [weak self] in self?.resumeHere(current: self?.lastNowPlaying) }
      return
    }
    showStatus("Pausing...")
    pauseAll { [weak self] paused, current in
      guard let self, paused.isEmpty else {
        return
      }
      self.resumeElsewhereOr { [weak self] in self?.resumeHere(current: current) }
    }
  }

  /// Resumes on another machine of the mesh when it paused last, else runs `here`.
  private func resumeElsewhereOr(_ here: @escaping () -> Void) {
    guard let resumeElsewhere else {
      here()
      return
    }
    resumeElsewhere { resumed in
      if !resumed {
        here()
      }
    }
  }

  /// Resumes what the last pause paused here, asking which player when it paused several.
  private func resumeHere(current: NowPlaying?) {
    let options = MediaPlayback.resumeOptions(lastPaused)
    if options.count > 1 {
      pickResume(options, current: current)
    } else {
      resume(MediaPlayback.resumeChoice(lastPaused), current: current)
    }
  }

  /// Shows a picker of the players the last pause paused, the one `resumeChoice` resumes first, and resumes the one
  /// picked; Escape resumes nothing.
  private func pickResume(_ options: [MediaSource], current: NowPlaying?) {
    statusAlert?.close()
    let lastNowPlaying = lastNowPlaying
    let rows = options.enumerated().map { index, source in
      PickerRow(text: source.displayName, subText: Self.detail(of: source, nowPlaying: lastNowPlaying), id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Resume the playback of",
        rows: { query in
          rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) }
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          self?.resume(options[row.id], current: current)
        }))
  }

  /// Returns what was playing in `source` when paused, as far as it is known: the title and app of the Now Playing
  /// session.
  private static func detail(of source: MediaSource, nowPlaying: NowPlaying?) -> String? {
    switch source {
    case .music:
      return "Music app"
    case .brave:
      return "The Brave tabs paused"
    case .nowPlaying:
      let app = nowPlaying?.bundleIdentifier.flatMap {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
      }.map { FileManager.default.displayName(atPath: $0.path) }
      return [nowPlaying?.title, app].compactMap { $0 }.joined(separator: " · ")
    }
  }

  /// Pauses Music, every Brave tab and the Now Playing session at once, each on its own queue, remembers what was
  /// paused, then calls `completion` on the main thread with it and the Now Playing session from before the pause.
  /// When Brave is still busy, or the pauses do not all end within `braveDeadline` seconds, e.g. a hung Brave tab
  /// blocking its scripting, `completion` gets what had paused by then.
  func pauseAll(completion: (([MediaSource], NowPlaying?) -> Void)? = nil) {
    let braveRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: MediaPlayback.braveBundleID)
      .isEmpty
    let nativePlayers = [PlayerApp.music].filter(\.isRunning)
    let pauseID = String(Int(Date().timeIntervalSince1970 * 1000))
    var paused: [MediaSource] = []
    var current: NowPlaying?
    var finished = false
    let finish = { [weak self] in
      guard let self, !finished else {
        return
      }
      finished = true
      if !paused.isEmpty && !self.holdPausing {
        self.changes += 1
      }
      if !paused.isEmpty {
        self.lastPaused = paused
        self.lastPausedAt = Date()
        self.lastNowPlaying = paused.contains(.nowPlaying) ? current : nil
        self.lastPauseID = pauseID
        self.log("Paused: " + paused.map(\.rawValue).joined(separator: ", "), "info")
        self.showStatus("All Paused")
      }
      completion?(paused, current)
    }
    let group = DispatchGroup()
    let done = { (source: MediaSource?) in
      DispatchQueue.main.async {
        if let source, !finished {
          paused.append(source)
        }
        group.leave()
      }
    }
    group.enter()
    PlayerApp.queue.async {
      var music = false
      for player in nativePlayers where player.isPlayingBlocking() {
        player.sendBlocking("pause")
        music = true
      }
      done(music ? .music : nil)
    }
    group.enter()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let playing = self?.nowPlaying()
      DispatchQueue.main.async { current = playing }
      // Brave playing pauses through it too: its tabs' scripts cannot reach a video embedded from another site.
      if MediaPlayback.shouldPauseNowPlaying(playing) {
        self?.mediaControl("pause")
        done(.nowPlaying)
      } else {
        done(nil)
      }
    }
    if braveRunning && braveJobs > 0 {
      warnOnce("Brave still busy, its tabs were not paused")
    } else if braveRunning {
      group.enter()
      onBraveQueue { [weak self] in
        guard let self else {
          done(nil)
          return
        }
        let target = self.braveTarget()
        let brave = self.runInBrave(MediaPlayback.pauseScript(id: pauseID), target: target) ?? 0
        if brave > 0 {
          self.pausedBraveTarget = target
        }
        done(brave > 0 ? .brave : nil)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.braveDeadline) { [weak self] in
      if !finished {
        self?.warnOnce("Brave or Now Playing did not answer within \(Self.braveDeadline)s, a Brave tab may hang")
      }
      finish()
    }
    group.notify(queue: .main) { [weak self] in
      if !finished {
        self?.lastWarning = nil
      }
      finish()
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
      guard let self else {
        return
      }
      let count = self.runInBrave(MusicFavorite.braveScript, target: self.braveTarget()) ?? 0
      DispatchQueue.main.async { completion(MusicFavorite.braveMessage(count: count)) }
    }
  }

  /// Logs `message` as a warning unless it was the last one, so a pause retried every minute logs a hang once.
  private func warnOnce(_ message: String) {
    guard message != lastWarning else {
      return
    }
    lastWarning = message
    log(message, "warning")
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
      let count = runInBrave(MediaPlayback.playingScript, target: braveTarget()), count > 0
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
      case .brave:
        _ = runInBrave(
          MediaPlayback.pauseScript(id: String(Int(Date().timeIntervalSince1970 * 1000))), target: braveTarget())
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

  /// What the last pause paused and when, nil when it paused nothing or was resumed since, for the mesh to pick the
  /// one machine to resume (`MediaMesh.resumableEvent`).
  var resumable: (pausedAt: Date, musicOnly: Bool)? {
    guard let lastPausedAt, !lastPaused.isEmpty else {
      return nil
    }
    return (lastPausedAt, lastPaused == [.music])
  }

  /// The app a resume plays here, as `resumeLast` picks it, nil when the last pause paused nothing.
  var resumesApp: String? {
    guard resumable != nil else {
      return nil
    }
    switch MediaPlayback.sourceToResume(MediaPlayback.resumeChoice(lastPaused), current: lastNowPlaying) {
    case .music: return "com.apple.Music"
    case .brave: return MediaPlayback.braveBundleID
    case .nowPlaying: return lastNowPlaying?.bundleIdentifier
    }
  }

  /// Resumes what the last pause paused, the player `MediaPlayback.resumeChoice` picks, without asking; returns
  /// false when it paused nothing.
  @discardableResult
  func resumeLast() -> Bool {
    guard let source = MediaPlayback.resumeChoice(lastPaused) else {
      return false
    }
    resume(source, current: lastNowPlaying)
    return true
  }

  /// Resumes `source`, counted in `changes` unless it ends a hold.
  private func resume(_ source: MediaSource?, current: NowPlaying?, counted: Bool = true) {
    lastPausedAt = nil
    if counted {
      changes += 1
    }
    let source = MediaPlayback.sourceToResume(source, current: current)
    switch source {
    case .music: PlayerApp.music.play()
    case .brave:
      let script = MediaPlayback.playScript(id: lastPauseID)
      onBraveQueue { [weak self] in
        guard let self else {
          return
        }
        _ = self.runInBrave(script, target: self.pausedBraveTarget)
      }
    case .nowPlaying:
      onBraveQueue { [weak self] in self?.mediaControl("play") }
    }
    showStatus("Play: " + source.displayName)
  }

  /// Returns the Brave tabs to script from the media sessions, every tab when they cannot be listed. Blocking: call on
  /// `braveQueue`.
  private func braveTarget() -> MediaPlayback.BraveTarget {
    do {
      let sessions = try MediaSessions.list()
      sessionsFailed = false
      return MediaPlayback.braveTarget(sessions)
    } catch {
      if !sessionsFailed {
        log("Could not list the media sessions, scripting every Brave tab: \(error)", "warning")
        sessionsFailed = true
      }
      return .every
    }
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

  /// Runs `script` in the Brave tabs of `target` (see `braveTarget`), returning the number it returned, 0 when it
  /// skips Brave, or nil when Brave refuses JavaScript from Apple
  /// Events, each tab having `braveTabTimeout` seconds; those that did not answer lately are skipped (see
  /// `unresponsiveTabs`). Blocking: call on `braveQueue`.
  private func runInBrave(_ script: String, target: MediaPlayback.BraveTarget) -> Int? {
    guard target != .skip else {
      return 0
    }
    do {
      let now = Date()
      unresponsiveTabs = unresponsiveTabs.filter { now.timeIntervalSince($0.value) < Self.unresponsiveTabSeconds }
      let skipped = unresponsiveTabs
      let tabs = MediaPlayback.tabs(try AppsCommand.tabs(app: Self.braveName), for: target)
      let result = try AppsCommand.runJavaScript(
        app: Self.braveName, source: script, timeout: Self.braveTabTimeout, in: tabs
      ) { skipped[$0.url] != nil }
      let failed = result["failed"] as? [String] ?? []
      for url in failed {
        unresponsiveTabs[url] = now
      }
      if !failed.isEmpty {
        log(
          "Skipping \(failed.count) Brave tabs not answering for \(Int(Self.unresponsiveTabSeconds / 60)) min", "info")
      }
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
