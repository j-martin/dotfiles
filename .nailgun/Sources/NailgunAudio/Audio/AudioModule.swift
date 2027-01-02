import AppKit
import CoreAudio
import NailgunCore
import NailgunKit

/// Audio devices, volume, and the media keys.
///
/// Settings of `nailgun.yaml`: `audioVolumes` (device name to default volume, percent), `audioInputPriority` and
/// `audioOutputPriority` (device names), `audioInputCheckSeconds` and `audioOutputMutedCheckSeconds`.
package final class AudioModule: Module {
  package static let name = "audio"

  private static let defaultVolumes = ["FiiO USB DAC-E10": 100, "USB-C to 3.5mm Headphone Jack Adapter": 25]
  private static let defaultInputPriority = ["RØDE VideoMic GO II", "Samson Q2U Microphone", "MacBook Pro Microphone"]
  private static let speakers = ["Built-in Output", "MacBook Pro Speakers"]

  /// Seconds after the default output device changes before checking if it is muted, so `outputUnplugged` mutes the
  /// speakers first and the events of a single change are handled once.
  private static let outputChangedDelay: TimeInterval = 0.5

  private let context: ModuleContext
  private let media: MediaController
  /// The output device `audio.holdMute` muted, unmuted by `audio.releaseHoldMute`.
  private var mutedByHold: AudioDevice?
  private var manualInputUID: String?
  /// Whether a call is going on, to pause the media once as it starts.
  private var phoneCall = PhoneCall()
  private var callTimer: DispatchSourceTimer?
  private static let callCheckSeconds: TimeInterval = 2
  /// The input devices connected at the last check, to tell the ones plugged in since.
  private var knownInputs: Set<String> = []
  /// The last decision about the input device logged, so a check every few seconds logs it once.
  private var lastInputDecision: String?
  /// The silenced output last logged, so the check every minute logs it once, until it is no longer silenced.
  private var silencedOutput: String?
  private var inputChangedWork: DispatchWorkItem?
  private var outputChangedWork: DispatchWorkItem?
  private var timers: [Timer] = []
  /// The media's `changes` once `media.pauseForFocus` paused, nil without one to resume.
  private var focusPause: Int?
  /// The answers `media.pauseForFocus` still waits for, here and from the mesh, and whether to resume once they came.
  private var focusPauseWaits = 0
  private var resumeAfterFocusPause = false

  package required init(context: ModuleContext) {
    self.context = context
    media = MediaController { message, level in
      context.log(message, level: level, logger: "media")
    }
  }

  private var volumes: [String: Int] {
    return context.settings.value("audioVolumes", as: [String: Int].self) ?? Self.defaultVolumes
  }

  package func start() {
    register()
    context.automation.register("media.toggleLockPause") { _ in Self.toggleLockPause() }
    media.start()
    AudioDevices.onDefaultOutputChange { [weak self] in
      self?.defaultOutputChanged()
    }
    DistributedNotificationCenter.default().addObserver(
      forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
    ) { [weak self] _ in
      guard LockPauseSwitch().isEnabled else {
        return
      }
      self?.media.pauseAll()
    }
    AudioDevices.onDevicesChange { [weak self] in self?.inputsChanged() }
    AudioDevices.onDefaultInputChange { [weak self] in self?.inputsChanged() }
    knownInputs = Set(AudioDevices.inputs.map(\.name))
    setDefaultInputDevice()
    startTimers()
    context.settings.onChange { [weak self] in self?.startTimers() }
    watchCalls()
  }

  /// Watches for a call (the Phone app, FaceTime, a call of the iPhone) taking the microphone, every few seconds off
  /// the main thread, and pauses every machine's media as one starts.
  private func watchCalls() {
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    timer.schedule(deadline: .now() + Self.callCheckSeconds, repeating: Self.callCheckSeconds)
    timer.setEventHandler { [weak self] in
      let recording = AudioProcesses.recording()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.phoneCall.observe(recording: recording) else {
          return
        }
        self.context.log("A call started: pausing the media", logger: Self.name)
        self.context.mesh.send(MediaMesh.pauseEvent)
        self.media.pauseAll()
      }
    }
    timer.resume()
    callTimer = timer
  }

  /// Turns the pause of the media on locking the screen off, or back on, kept across restarts.
  private static func toggleLockPause() {
    let enabled = !LockPauseSwitch().isEnabled
    do {
      try LockPauseSwitch().set(enabled: enabled)
    } catch {
      Alert.show("Could not keep whether locking the screen pauses the media: \(error)", seconds: 6)
      return
    }
    Alert.show(enabled ? "Locking the screen pauses the media" : "Locking the screen no longer pauses the media")
  }

  /// A device was plugged in or out, or macOS changed the default input: checks the input device a moment later, once
  /// the devices settle, a device plugged in that ranks above the one picked by hand ending that pick.
  private func inputsChanged() {
    inputChangedWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else {
        return
      }
      let inputs = AudioDevices.inputs.map(\.name)
      let added = Set(inputs).subtracting(self.knownInputs)
      self.knownInputs = Set(inputs)
      if let uid = self.manualInputUID, let manual = AudioDevices.device(uid: uid)?.name,
        !added.isDisjoint(with: AudioPolicy.ranking(above: manual, priority: self.inputPriority, available: inputs))
      {
        self.context.log(
          "\(added.sorted().joined(separator: ", ")) plugged in, ending the pick of \(manual)", logger: Self.name)
        self.manualInputUID = nil
      }
      self.setDefaultInputDevice()
    }
    inputChangedWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
  }

  private var inputPriority: [String] {
    return context.settings.value("audioInputPriority", as: [String].self) ?? Self.defaultInputPriority
  }

  /// Logs `decision` about the input device unless it is the last one logged.
  private func logInput(_ decision: String) {
    guard decision != lastInputDecision else {
      return
    }
    lastInputDecision = decision
    context.log(decision, logger: Self.name)
  }

  /// Checks the input device and the silenced output every `audioInputCheckSeconds` and
  /// `audioOutputMutedCheckSeconds`, replacing the timers of the previous settings.
  private func startTimers() {
    let inputSeconds = context.settings.value("audioInputCheckSeconds", as: Double.self) ?? 30
    let mutedSeconds = context.settings.value("audioOutputMutedCheckSeconds", as: Double.self) ?? 60
    for timer in timers {
      timer.invalidate()
    }
    timers = [
      Timer.scheduledTimer(withTimeInterval: inputSeconds, repeats: true) { [weak self] _ in
        self?.setDefaultInputDevice()
      },
      Timer.scheduledTimer(withTimeInterval: mutedSeconds, repeats: true) { [weak self] _ in
        self?.pauseAllIfOutputSilenced()
      },
    ]
  }

  private func register() {
    let automation = context.automation
    automation.register("audio.pickOutputDevice") { [weak self] _ in self?.pickDevice(input: false) }
    automation.register("audio.pickInputDevice") { [weak self] _ in self?.pickDevice(input: true) }
    registerMedia()
    automation.register("audio.holdMute") { [weak self] _ in self?.holdMute() }
    automation.register("audio.releaseHoldMute") { [weak self] _ in self?.releaseHoldMute() }
    automation.register("audio.changeVolume") { [weak self] arguments in
      guard let increment = arguments.first?.number else {
        return
      }
      self?.changeVolume(by: increment)
    }
    automation.register("audio.setVolume") { [weak self] arguments in
      guard let argument = arguments.first else {
        return
      }
      self?.setVolume(argument.number.map { .percent($0) } ?? .defaultForDevice)
    }
  }

  // MARK: Media

  /// Registers the playback actions, `media.*`, the volume and devices staying `audio.*`.
  private func registerMedia() {
    let automation = context.automation
    automation.register("media.current") { _ in Self.displayCurrentTrack() }
    automation.register("media.sessions") { [weak self] _ in self?.showMediaSessions() }
    automation.register("media.next") { _ in
      PlayerApp.music.send("next track") { Self.displayCurrentTrack() }
    }
    automation.register("media.previous") { _ in
      PlayerApp.music.send("previous track") { Self.displayCurrentTrack() }
    }
    automation.register("media.favorite") { [weak self] _ in self?.favoriteCurrentSong() }
    automation.register("media.playpause") { [weak self] _ in self?.media.toggle() }
    // Pauses what plays until `media.releaseHoldPause`, e.g. while dictating, on the other machines of the mesh too.
    automation.register("media.holdPause") { [weak self] _ in
      self?.media.holdPause()
      self?.context.mesh.send(MediaMesh.holdPauseEvent)
    }
    automation.register("media.releaseHoldPause") { [weak self] _ in
      self?.media.releaseHoldPause()
      self?.context.mesh.send(MediaMesh.releaseHoldPauseEvent)
    }
    // Pauses every other player, on the other machines of the mesh too, then plays Music.
    automation.register("media.playMusic") { [weak self] _ in
      self?.context.mesh.send(MediaMesh.pauseEvent)
      self?.media.pauseAll { _, _ in
        PlayerApp.music.play()
        Alert.show("🎵 Music")
      }
    }
    automation.register("media.pauseAll") { [weak self] _ in
      self?.context.mesh.send(MediaMesh.pauseEvent)
      self?.media.pauseAll { paused, _ in
        if paused.isEmpty {
          Alert.show("Nothing playing")
        }
      }
    }
    automation.register("media.resume") { [weak self] _ in self?.resumeOne() }
    // This machine alone, for `nailgun media pause` and `resume` without a mesh node.
    automation.register("media.pauseHere") { [weak self] _ in self?.media.pauseAll() }
    automation.register("media.resumeHere") { [weak self] _ in self?.media.resumeLast() }
    // Focusing an agent in Herdr pauses everywhere, the focus leaving the agents resumes (`AgentFocusPause`).
    automation.register("media.pauseForFocus") { [weak self] _ in self?.pauseForFocus() }
    automation.register("media.resumeFocusPause") { [weak self] _ in self?.resumeFocusPause() }
    handleMeshEvents()
  }

  /// Pauses every machine as the focus lands on an agent in Herdr (`AgentFocusPause`), remembering it once one paused
  /// something, here or in the mesh, whichever answers first, so leaving resumes without waiting for a slow machine.
  private func pauseForFocus() {
    focusPause = nil
    resumeAfterFocusPause = false
    focusPauseWaits = 2
    // The pause here counts in `changes`: once done, it is the count to compare, whatever the mesh answered first.
    let answered = { [weak self] (paused: Bool, here: Bool) in
      guard let self else {
        return
      }
      self.focusPauseWaits -= 1
      if paused && self.focusPause == nil {
        self.showFocusPaused()
      }
      if paused && (here || self.focusPause == nil) {
        self.focusPause = self.media.changes
      }
      if self.focusPauseWaits == 0 && self.resumeAfterFocusPause {
        self.resumeFocusPause()
      }
    }
    context.mesh.request(MediaMesh.pauseEvent, timeout: 3) { replies in
      answered(replies.contains { (Int($0.arguments.first ?? "") ?? 0) > 0 }, false)
    }
    media.pauseAll { paused, _ in answered(!paused.isEmpty, true) }
  }

  /// Tells that focusing an agent paused the media, with the keys turning that off.
  private func showFocusPaused() {
    let shortcut = context.automation.shortcut(forAction: "herdr.toggleAgentFocusPause")
    Alert.show("⏸ Paused for the agent" + (shortcut.map { "\n\($0) stops pausing for agents" } ?? ""), seconds: 2.5)
  }

  /// Resumes what `pauseForFocus` paused, unless something paused or resumed since, e.g. by hand; once its pause is
  /// done when it is still going.
  private func resumeFocusPause() {
    if focusPauseWaits > 0 {
      resumeAfterFocusPause = true
      return
    }
    resumeAfterFocusPause = false
    guard let paused = focusPause else {
      return
    }
    focusPause = nil
    if paused == media.changes {
      resumeOne()
    } else {
      context.log("Not resuming after the agent focus: paused or resumed since", level: "debug", logger: "media")
    }
  }

  /// Resumes what was paused on one machine of the mesh only, this one included: the one that paused last, Music
  /// losing to any other player (`MediaMesh.choose`).
  private func resumeOne() {
    resumeOnMachineThatPausedLast { [weak self] machine in
      guard let machine else {
        Alert.show("Nothing paused to resume")
        return
      }
      if machine == self?.context.mesh.name {
        self?.media.resumeLast()
      }
    }
  }

  /// Asks the machines of the mesh what they paused last and resumes on the one `MediaMesh.choose` picks when it is
  /// another machine, then calls `done` with the machine picked, this one's name for this one, nil when none paused
  /// anything.
  private func resumeOnMachineThatPausedLast(done: @escaping (String?) -> Void) {
    context.mesh.request(MediaMesh.resumableEvent) { [weak self] replies in
      guard let self else {
        return
      }
      let here = self.context.mesh.name ?? ""
      var paused = replies.compactMap { MediaMesh.paused(by: $0.from, reply: $0.arguments) }
      if let resumable = self.media.resumable {
        paused.append(MediaMesh.Paused(machine: here, pausedAt: resumable.pausedAt, musicOnly: resumable.musicOnly))
      }
      let machine = MediaMesh.choose(paused)
      if let machine, machine != here {
        self.context.log("Resuming on \(machine)", logger: "media")
        self.context.mesh.send(MediaMesh.resumeEvent, to: machine)
        Alert.show("Resuming on \(machine)")
      }
      done(machine)
    }
  }

  // MARK: Volume

  private enum VolumeTarget {
    case percent(Double)
    case defaultForDevice
  }

  private func changeVolume(by increment: Double) {
    guard let device = AudioDevices.defaultOutput, let current = device.volume else {
      Alert.show("No output volume")
      return
    }
    switch AudioPolicy.volumeChange(current: current, by: increment) {
    case .mute:
      device.setVolume(0)
      device.setMuted(true)
      Alert.show("Muted")
    case .set(let value):
      device.setMuted(false)
      setVolume(.percent(Double(value)))
    }
  }

  private func setVolume(_ target: VolumeTarget) {
    guard let device = AudioDevices.defaultOutput else {
      return
    }
    let name = device.name
    let value: Double
    switch target {
    case .percent(let percent): value = percent
    case .defaultForDevice: value = Double(AudioPolicy.defaultVolume(of: name, volumes: volumes))
    }
    device.setBalance(0.5)
    device.setMuted(false)
    device.setVolume(value)
    Alert.show("Volume for \(name) set to \(Int(value)) %")
  }

  // MARK: Devices

  private func pickDevice(input: Bool) {
    let devices = (input ? AudioDevices.inputs : AudioDevices.outputs).sorted {
      $0.name.lowercased() < $1.name.lowercased()
    }
    let currentUID = (input ? AudioDevices.defaultInput : AudioDevices.defaultOutput)?.uid
    let rows = devices.enumerated().map { index, device in
      PickerRow(
        text: (device.uid == currentUID ? "✓ " : "   ") + device.name, subText: device.transportType, id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: input ? "Audio input device" : "Audio output device",
        rows: { query in
          rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) }
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          self?.select(devices[row.id], input: input)
        }))
  }

  private func select(_ device: AudioDevice, input: Bool) {
    guard AudioDevices.device(uid: device.uid) != nil else {
      Alert.show("Device not found")
      return
    }
    let ok = input ? AudioDevices.setDefaultInput(device) : AudioDevices.setDefaultOutput(device, effects: true)
    if ok && input {
      manualInputUID = device.uid
    }
    Alert.show((ok ? "" : "Failed: ") + (input ? "Input" : "Output") + " Device: " + device.name)
  }

  /// Sets the default input to the first connected device of the priority list, alerting only when it changes. A
  /// device picked manually wins while it is connected.
  private func setDefaultInputDevice() {
    if let uid = manualInputUID {
      if let manual = AudioDevices.device(uid: uid) {
        logInput("Input device: \(manual.name), picked by hand")
        return
      }
      manualInputUID = nil
    }
    let inputs = AudioDevices.inputs
    let current = AudioDevices.defaultInput
    let ranked = AudioPolicy.connected(priority: inputPriority, available: inputs.map(\.name))
    for name in ranked {
      guard let device = inputs.first(where: { $0.name == name }) else {
        continue
      }
      if current?.uid == device.uid {
        logInput("Input device: \(name), first connected of audioInputPriority")
        return
      }
      if AudioDevices.setDefaultInput(device) {
        logInput("Input device: \(name) instead of \(current?.name ?? "none"), first connected of audioInputPriority")
        Alert.show("Input Device: \(name)")
        return
      }
      context.log("Could not make \(name) the input device", level: "error", logger: Self.name)
    }
    if ranked.isEmpty {
      logInput(
        "Input device: \(current?.name ?? "none"), none of audioInputPriority connected among "
          + inputs.map(\.name).joined(separator: ", "))
    }
  }

  // MARK: Output changes

  /// The default output changed: mutes the built-in speakers, pauses Music, and checks the input device. A moment
  /// later, pauses everything when the new output is muted.
  private func defaultOutputChanged() {
    muteSpeakers()
    PlayerApp.music.send("pause")
    setDefaultInputDevice()
    outputChangedWork?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.pauseAllIfOutputSilenced() }
    outputChangedWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.outputChangedDelay, execute: work)
  }

  /// Mutes the output device, e.g. while dictating, unless it already is; `releaseHoldMute` unmutes it.
  private func holdMute() {
    guard mutedByHold == nil, let device = AudioDevices.defaultOutput, !device.isMuted, device.setMuted(true) else {
      return
    }
    mutedByHold = device
  }

  /// Unmutes the output device `holdMute` muted, leaving alone one muted otherwise.
  private func releaseHoldMute() {
    guard let device = mutedByHold else {
      return
    }
    mutedByHold = nil
    device.setMuted(false)
  }

  private func muteSpeakers() {
    for device in AudioDevices.outputs where Self.speakers.contains(device.name) {
      device.setVolume(0)
      device.setMuted(true)
    }
  }

  /// Pauses here when another machine of the mesh pauses, replying how many players paused, so its play/pause key
  /// does not resume there, holds the pause while another machine dictates, and resumes when the machine resuming
  /// picks this one (`MediaMesh`).
  private func handleMeshEvents() {
    media.pauseElsewhere = { [weak self] done in
      guard let self else {
        return
      }
      self.context.mesh.request(MediaMesh.pauseEvent) { replies in
        done(replies.contains { (Int($0.arguments.first ?? "") ?? 0) > 0 })
      }
    }
    media.resumeElsewhere = { [weak self] done in
      self?.resumeOnMachineThatPausedLast { machine in
        done(machine != nil && machine != self?.context.mesh.name)
      }
    }
    let pause = MeshEventInfo(
      event: MediaMesh.pauseEvent,
      summary: "Pauses every player playing: Music, the Brave tabs, the Now Playing session.",
      reply: "How many players it paused")
    context.mesh.handle(pause) { [weak self] _, from, reply in
      self?.context.log("Pausing for \(from)", logger: "media")
      self?.media.pauseAll { paused, _ in reply([String(paused.count)]) }
    }
    let hold = MeshEventInfo(
      event: MediaMesh.holdPauseEvent, summary: "Keeps the players paused, e.g. while another machine dictates.")
    context.mesh.handle(hold) { [weak self] _, _, _ in self?.media.holdPause() }
    let release = MeshEventInfo(
      event: MediaMesh.releaseHoldPauseEvent, summary: "Lets the players play again after media.holdPause.")
    context.mesh.handle(release) { [weak self] _, _, _ in self?.media.releaseHoldPause() }
    let resumable = MeshEventInfo(
      event: MediaMesh.resumableEvent, summary: "Tells when its last pause paused something, to resume one machine.",
      reply: "When it paused, and whether it paused Music only", offered: false)
    context.mesh.handle(resumable) { [weak self] _, _, reply in
      reply(self?.media.resumable.map { MediaMesh.reply(pausedAt: $0.pausedAt, musicOnly: $0.musicOnly) } ?? [])
    }
    let sessions = MeshEventInfo(
      event: MediaListing.event, summary: "Lists its media sessions, playing or paused, and what a resume plays.",
      reply: "The sessions as JSON, the app a resume plays, when it paused and whether Music only", offered: false)
    context.mesh.handle(sessions) { [weak self] _, _, reply in
      let resumable = self?.media.resumable
      let resumes = self?.media.resumesApp
      DispatchQueue.global(qos: .userInitiated).async {
        let list = (try? MediaSessions.list()) ?? []
        DispatchQueue.main.async {
          reply(
            MediaListing.reply(
              sessions: list, resumes: resumes, pausedAt: resumable?.pausedAt, musicOnly: resumable?.musicOnly ?? false)
          )
        }
      }
    }
    handleDeviceEvents()
    let resume = MeshEventInfo(event: MediaMesh.resumeEvent, summary: "Resumes what its last pause paused.")
    context.mesh.handle(resume) { [weak self] _, from, _ in
      self?.context.log("Resuming for \(from)", logger: "media")
      self?.media.resumeLast()
    }
  }

  /// Lets the other machines list the audio devices here and pick the output or input one, by name.
  private func handleDeviceEvents() {
    let list = MeshEventInfo(
      event: "audio.devices", summary: "Lists the audio devices, the default ones marked ✓.",
      arguments: [.init(name: "kind", summary: "output or input", values: ["output", "input"], optional: true)],
      reply: "The devices' names")
    context.mesh.handle(list) { arguments, _, reply in
      let input = arguments.first == "input"
      let current = (input ? AudioDevices.defaultInput : AudioDevices.defaultOutput)?.uid
      reply(
        (input ? AudioDevices.inputs : AudioDevices.outputs).map { ($0.uid == current ? "✓ " : "") + $0.name }.sorted())
    }
    for input in [false, true] {
      let kind = input ? "input" : "output"
      let info = MeshEventInfo(
        event: input ? "audio.setInputDevice" : "audio.setOutputDevice", summary: "Makes a device the default \(kind).",
        arguments: [
          .init(name: "device", summary: "Its name", listedBy: "audio.devices", listedWith: [kind])
        ], reply: "What it did")
      context.mesh.handle(info) { [weak self] arguments, from, reply in
        let name = MeshEventInfo.Argument.value(ofListed: arguments.first ?? "")
        guard let device = (input ? AudioDevices.inputs : AudioDevices.outputs).first(where: { $0.name == name })
        else {
          reply(["No \(kind) device named \(name)"])
          return
        }
        self?.context.log("Default \(kind) \(device.name) for \(from)", logger: "audio")
        self?.select(device, input: input)
        reply(["Default \(kind): \(device.name)"])
      }
    }
  }

  private func pauseAllIfOutputSilenced() {
    guard let device = AudioDevices.defaultOutput,
      AudioPolicy.isSilenced(muted: device.isMuted, volume: device.volume)
    else {
      silencedOutput = nil
      return
    }
    if device.name != silencedOutput {
      context.log("Output muted: \(device.name)", logger: "audio")
      silencedOutput = device.name
    }
    media.pauseAll()
  }

  // MARK: Music

  /// Favorites Music's current track when Music plays, else likes the song of the Brave tab playing one.
  private func favoriteCurrentSong() {
    let music = PlayerApp.music
    let showBrave = { [weak self] in
      self?.media.favoriteInBrave { message in
        Alert.show(message ?? "Nothing playing to favorite", seconds: 1.75)
      }
    }
    guard music.isRunning else {
      showBrave()
      return
    }
    PlayerApp.queue.async {
      let playing = music.isPlayingBlocking()
      DispatchQueue.main.async {
        guard playing else {
          showBrave()
          return
        }
        music.favoriteCurrentTrack { message in
          Alert.show(message ?? "Music is not playing", seconds: 1.75)
        }
      }
    }
  }

  /// Shows every media session of the Mac, playing or paused, see `nailgun media list`.
  private func showMediaSessions() {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let result = Result { try MediaSessions.list() }
      DispatchQueue.main.async {
        switch result {
        case .success(let sessions):
          Alert.show(sessions.isEmpty ? "No media session" : sessions.map(\.line).joined(separator: "\n"), seconds: 4)
        case .failure(let error):
          self?.context.log("Could not list the media sessions: \(error)", level: "error", logger: "audio")
          Alert.show("Could not list the media sessions")
        }
      }
    }
  }

  private static func displayCurrentTrack() {
    PlayerApp.music.currentTrack { track in
      guard let track, track.count == 3 else {
        Alert.show("Music is not playing")
        return
      }
      Alert.show(track.joined(separator: "\n"), seconds: 1.75)
    }
  }
}
