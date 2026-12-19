import AVFoundation
import AppKit
import NailgunCore

/// Push-to-talk dictation with Parakeet TDT v3, which learns from its corrections: hold the `dictation.key` (F3 by
/// default) to dictate, or tap it twice to keep dictating until it is pressed again or Escape is. What plays is paused
/// meanwhile, and an overlay shows the transcript live. Once the key is released the transcript, with the vocabulary
/// replacements, is pasted into the focused app; released with shift, the picker edits it first, the edit saved as
/// what was said. Each clip and what the model heard go to the history; `dictation.correctLast` saves what was
/// actually said, adding the clip to the manifest `nailgun dictation fine-tune` trains the model on.
final class DictationModule: Module {
  static let name = "dictation"
  /// Recordings shorter than this, in seconds, are dropped, e.g. a key tapped once by mistake, which records until
  /// the latch's double tap window is over.
  private static let minimumSeconds = 0.6
  private static let escapeKeyCode: Int64 = 53
  /// Seconds between the transcriptions of the live preview.
  private static let previewSeconds = 0.8
  /// Characters of the live preview shown at most, its end kept.
  private static let previewLength = 280

  private let context: ModuleContext
  private let settings: DictationSettings
  private let store: DictationStore
  private let recorder = DictationRecorder()
  private let transcriber = DictationTranscriber()
  /// Serial queue of the files: clips, history and manifest.
  private let queue = DispatchQueue(label: "nailgun.dictation", qos: .userInitiated)
  private var keyTap: CFMachPort?
  private var latch = HoldKeyLatch()
  private var listening: Alert?
  private var previewTimer: Timer?
  /// Whether a preview transcription is running, so they never pile up.
  private var previewing = false
  /// Bumped when a recording stops, so a late preview of it is dropped.
  private var session = 0

  init(context: ModuleContext) {
    self.context = context
    settings = context.settings.value("dictation", as: DictationSettings.self) ?? DictationSettings()
    store = DictationStore(paths: DictationPaths(dataDir: settings.dataDir))
  }

  func start() {
    context.automation.register("dictation.correctLast") { [weak self] _ in self?.correctLast() }
    context.automation.register("dictation.reloadModel") { [weak self] _ in self?.loadModel() }
    context.automation.register("dictation.toggle") { [weak self] _ in self?.toggle() }
    guard settings.enabled else {
      return
    }
    AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
      if !granted {
        self?.log("Microphone access is not granted to Nailgun, dictation cannot record", "warning")
      }
    }
    loadModel()
    tapKey()
  }

  // MARK: Model

  private func loadModel() {
    log("Loading the dictation model", "info")
    transcriber.load(modelDir: store.paths.modelDir) { [weak self] result in
      switch result {
      case .success(let description):
        self?.log("Loaded the \(description)", "info")
      case .failure(let error):
        self?.log("Could not load the dictation model: \(error)", "error")
        Alert.show("Dictation - Could not load the model (see logs)")
      }
    }
  }

  // MARK: Key

  /// Listens to the dictation key and Escape at the HID level, as `MediaController` does, so the keys still reach the
  /// apps and the players pause too when the key is in `audioPauseWhileHeldKeys`.
  private func tapKey() {
    let callback: CGEventTapCallBack = { _, type, event, info in
      if let info {
        Unmanaged<DictationModule>.fromOpaque(info).takeUnretainedValue().handle(type: type, event: event)
      }
      return Unmanaged.passUnretained(event)
    }
    let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue))
    guard
      let tap = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      log("Could not tap the dictation key, Accessibility is not granted", "warning")
      return
    }
    keyTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  private func handle(type: CGEventType, event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let keyTap {
        CGEvent.tapEnable(tap: keyTap, enable: true)
      }
      return
    }
    guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
      return
    }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let isDown = type == .keyDown
    let edit = event.flags.contains(.maskShift)
    if keyCode == Self.escapeKeyCode, isDown {
      DispatchQueue.main.async { [weak self] in
        guard let self else {
          return
        }
        self.apply(self.latch.escape(), edit: false)
      }
      return
    }
    guard keyCode == Int64(settings.key) else {
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        return
      }
      if isDown {
        self.apply(self.latch.down(at: Date()), edit: edit)
        return
      }
      let action = self.latch.up(at: Date())
      self.apply(action, edit: edit)
      if action == .none {
        DispatchQueue.main.asyncAfter(deadline: .now() + self.latch.window + 0.05) { [weak self] in
          guard let self else {
            return
          }
          self.apply(self.latch.tapExpired(at: Date()), edit: false)
        }
      }
    }
  }

  /// Starts recording on `pause`, the players' word for the key going down, and stops on `resume`, editing the
  /// transcript before pasting it when `edit`.
  private func apply(_ action: HoldKeyLatch.Action, edit: Bool) {
    switch action {
    case .pause:
      startRecording()
    case .resume:
      stopRecording(edit: edit)
    case .none:
      if latch.latched {
        listening?.update(previewPrefix)
      }
    }
  }

  /// Starts dictating, or stops and transcribes when dictating, e.g. from a hotkey.
  private func toggle() {
    if recorder.isRecording {
      stopRecording(edit: false)
    } else {
      startRecording()
    }
  }

  private var previewPrefix: String {
    return latch.latched ? "🎙️ Key again or Escape to stop, ⇧ to edit" : "🎙️ Release to paste, with ⇧ to edit"
  }

  // MARK: Recording

  private func startRecording() {
    guard !recorder.isRecording else {
      return
    }
    guard transcriber.isLoaded else {
      Alert.show("Dictation - The model is still loading")
      return
    }
    do {
      try recorder.start()
      context.automation.run(action: "audio.holdPause")
      listening = Alert.show(previewPrefix, seconds: 3600)
      previewTimer = Timer.scheduledTimer(withTimeInterval: Self.previewSeconds, repeats: true) { [weak self] _ in
        self?.preview()
      }
    } catch {
      log("Could not start recording: \(error)", "error")
      Alert.show("Dictation - Could not record (see logs)")
    }
  }

  /// Transcribes what was recorded so far into the overlay.
  private func preview() {
    guard recorder.isRecording, !previewing else {
      return
    }
    let samples = recorder.snapshot()
    guard Double(samples.count) / DictationRecorder.sampleRate >= Self.minimumSeconds else {
      return
    }
    previewing = true
    let current = session
    transcriber.transcribe(samples) { [weak self] result in
      guard let self else {
        return
      }
      self.previewing = false
      guard current == self.session, case .success(let text) = result, !text.isEmpty else {
        return
      }
      let shown = self.replacements().apply(to: text)
      let tail = shown.count > Self.previewLength ? "…" + shown.suffix(Self.previewLength) : shown
      self.listening?.update(self.previewPrefix + "\n" + tail)
    }
  }

  private func stopRecording(edit: Bool) {
    guard recorder.isRecording else {
      return
    }
    session += 1
    previewTimer?.invalidate()
    previewTimer = nil
    listening?.close()
    listening = nil
    let samples = recorder.stop()
    context.automation.run(action: "audio.releaseHoldPause")
    let duration = Double(samples.count) / DictationRecorder.sampleRate
    guard duration >= Self.minimumSeconds else {
      return
    }
    let clip = Clip(
      samples: samples, duration: duration, app: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    transcriber.transcribe(samples) { [weak self] result in
      guard let self else {
        return
      }
      switch result {
      case .success(let text) where text.isEmpty:
        Alert.show("Dictation - Nothing heard")
      case .success(let text):
        if edit {
          self.promptEdit(text: text, clip: clip)
        } else {
          self.paste(text: text, clip: clip, corrected: nil)
        }
      case .failure(let error):
        self.log("Could not transcribe: \(error)", "error")
        Alert.show("Dictation - Could not transcribe (see logs)")
      }
    }
  }

  /// A recording: its 16 kHz samples, its seconds and the bundle identifier of the app it goes to.
  private struct Clip {
    var samples: [Float]
    var duration: Double
    var app: String?
  }

  /// Edits what the model heard in the picker: ⏎ pastes the edit and saves it as what was said, Escape pastes nothing
  /// but still saves the clip.
  private func promptEdit(text: String, clip: Clip) {
    Picker.shared.show(
      PickerRequest(
        placeholder: "What you said",
        query: text,
        rows: { [weak self] query in
          [
            PickerRow(
              text: "Paste: " + (self?.replacements().apply(to: query) ?? query), subText: "Heard: " + text, id: 0)
          ]
        },
        onChoose: { [weak self] row, query in
          guard let self else {
            return
          }
          let edited = query.trimmingCharacters(in: .whitespacesAndNewlines)
          if row != nil, !edited.isEmpty {
            self.paste(text: edited, clip: clip, corrected: edited, heard: text)
          } else {
            self.save(clip: clip, heard: text, pasted: "", corrected: nil)
          }
        },
        message: "⏎ pastes it and saves it as what you said, to fine-tune the model on; Escape drops it"))
  }

  /// Pastes `text` with its replacements, then saves the clip, what was heard and, when given, what was said.
  private func paste(text: String, clip: Clip, corrected: String?, heard: String? = nil) {
    let pasted = replacements().apply(to: text)
    Pasteboard.paste(RenderedSnippet(text: pasted), pasteDelay: 0.1, restoreDelay: 0.5)
    save(clip: clip, heard: heard ?? text, pasted: pasted, corrected: corrected)
  }

  /// Saves the clip as a WAV and its record in the history, adding it to the training manifest when `corrected`.
  private func save(clip: Clip, heard: String, pasted: String, corrected: String?) {
    let id = UUID().uuidString.lowercased()
    let record = DictationRecord(
      id: id, createdAt: ISO8601DateFormatter().string(from: Date()),
      audioFilepath: (store.paths.wavsDir as NSString).appendingPathComponent(id + ".wav"), duration: clip.duration,
      rawText: heard, pastedText: pasted, app: clip.app)
    queue.async { [store, weak self] in
      do {
        try FileManager.default.createDirectory(atPath: store.paths.wavsDir, withIntermediateDirectories: true)
        try DictationRecorder.writeWAV(clip.samples, to: record.audioFilepath)
        try store.append(record)
        if let corrected {
          try store.correct(id: id, text: corrected)
        }
      } catch {
        self?.log("Could not save the dictation \(id): \(error)", "error")
      }
    }
  }

  private func replacements() -> DictationReplacements {
    guard let path = settings.vocabulary, let data = FileManager.default.contents(atPath: path),
      let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else {
      return DictationReplacements([])
    }
    return DictationReplacements(vocabulary: document)
  }

  // MARK: Correction

  /// Asks what was actually said in the last dictation, starting from what the model heard, and saves it for
  /// `nailgun dictation fine-tune`.
  private func correctLast() {
    queue.async { [store, weak self] in
      let last = Result { try store.last() }
      DispatchQueue.main.async {
        switch last {
        case .success(let record?):
          self?.promptCorrection(record)
        case .success(nil):
          Alert.show("Dictation - Nothing dictated yet")
        case .failure(let error):
          self?.log("Could not read the dictation history: \(error)", "error")
          Alert.show("Dictation - Could not read the history (see logs)")
        }
      }
    }
  }

  private func promptCorrection(_ record: DictationRecord) {
    Picker.shared.show(
      PickerRequest(
        placeholder: "What you actually said",
        query: record.correctedText ?? record.rawText,
        rows: { query in
          [
            PickerRow(
              text: "Save for fine-tuning: " + query,
              subText: "Heard: \(record.rawText)   ·   pasted: \(record.pastedText)", id: 0)
          ]
        },
        onChoose: { [weak self] row, query in
          guard row != nil else {
            return
          }
          self?.saveCorrection(id: record.id, text: query)
        },
        message:
          "Type what you said, word for word, as the model should hear it (\(String(format: "%.1f", record.duration)) s clip)"
      ))
  }

  private func saveCorrection(id: String, text: String) {
    queue.async { [store, weak self] in
      let saved = Result { try store.correct(id: id, text: text) }
      DispatchQueue.main.async {
        switch saved {
        case .success(let count?):
          Alert.show("Dictation - Saved, \(count) clips to fine-tune on")
        case .success(nil):
          Alert.show("Dictation - Nothing saved: empty text")
        case .failure(let error):
          self?.log("Could not save the correction of \(id): \(error)", "error")
          Alert.show("Dictation - Could not save the correction (see logs)")
        }
      }
    }
  }

  private func log(_ message: String, _ level: String) {
    context.log(message, level: level, logger: Self.name)
  }
}
