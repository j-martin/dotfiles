import AVFoundation
import AppKit
import NailgunCore

/// Push-to-talk dictation with Parakeet TDT v3, which learns from its corrections: hold the `dictation.key` (F3 by
/// default) to dictate, or tap it twice to keep dictating until it is pressed again; Escape cancels it. What plays is
/// paused meanwhile, and an overlay shows the transcript live. Once the key is released the transcript, with the
/// replacements of the vocabulary snippets, is pasted into the focused app; the `editKey` (Tab by default), pressed
/// while dictating, stops and opens the picker on it instead, the edit saved as what was said. Each clip and what the
/// model heard go to the history; `dictation.correctLast` saves what was actually said, adding the clip to the
/// manifest `nailgun dictation fine-tune` trains the model on.
final class DictationModule: Module {
  static let name = "dictation"
  /// Recordings shorter than this, in seconds, are dropped, e.g. a key tapped once by mistake, which records until
  /// the latch's double tap window is over.
  private static let minimumSeconds = 0.6
  private static let escapeKeyCode: Int64 = 53
  /// Seconds between the transcriptions of the live preview.
  private static let previewSeconds = 0.8
  /// Lines of the live preview's transcript at most, its start cut so its end shows.
  private static let previewLines = 4

  private let context: ModuleContext
  private let settings: DictationSettings
  private let paths: DictationPaths
  /// Opened on `queue` once needed, only used there.
  private var database: DictationDatabase?
  private let recorder = DictationRecorder()
  private let transcriber = DictationTranscriber()
  /// Serial queue of the database.
  private let queue = DispatchQueue(label: "nailgun.dictation", qos: .userInitiated)
  private var keyTap: CFMachPort?
  private var latch = HoldKeyLatch()
  /// The edit key or Escape, when it went down while dictating, so its release is swallowed too.
  private var swallowing = Set<Int64>()
  /// The snippet file of the vocabulary, see `replacements`.
  private let vocabularySource: String?
  private var vocabulary: (modified: Date?, replacements: DictationReplacements)?
  private var listening: Alert?
  private var previewTimer: Timer?
  /// Whether a preview transcription is running, so they never pile up.
  private var previewing = false
  /// Bumped when a recording stops, so a late preview of it is dropped.
  private var session = 0

  init(context: ModuleContext) {
    self.context = context
    settings = context.settings.value("dictation", as: DictationSettings.self) ?? DictationSettings()
    paths = DictationPaths(dataDir: settings.dataDir)
    vocabularySource = (try? SnippetsConfig.read(path: SnippetsConfig.defaultPath))?.vocabulary?.source
  }

  func start() {
    context.automation.register("dictation.correctLast") { [weak self] _ in self?.correctLast() }
    context.automation.register("dictation.pick") { [weak self] _ in self?.pick() }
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
    queue.async { [weak self] in
      self?.importLegacyHistory()
    }
  }

  /// Returns the database, opening it the first time; call it on `queue`.
  private func openDatabase() throws -> DictationDatabase {
    if let database {
      return database
    }
    let opened = try DictationDatabase(path: paths.databasePath)
    database = opened
    return opened
  }

  /// Imports the JSON lines history and its WAVs from before the database once, the clips encoded as FLAC, then
  /// removes them, keeping the history renamed `.migrated`. Runs on `queue`.
  private func importLegacyHistory() {
    let manager = FileManager.default
    guard manager.fileExists(atPath: paths.legacyHistoryPath) else {
      return
    }
    do {
      let database = try openDatabase()
      let legacy = try DictationHistory.legacy(String(contentsOfFile: paths.legacyHistoryPath, encoding: .utf8))
      var imported = 0
      for dictation in legacy where try !database.contains(id: dictation.record.id) {
        guard manager.fileExists(atPath: dictation.audioFilepath) else {
          log("Skipped the dictation \(dictation.record.id): its clip \(dictation.audioFilepath) is missing", "warning")
          continue
        }
        let audio = try DictationRecorder.encode(DictationRecorder.read(path: dictation.audioFilepath))
        var record = dictation.record
        record.audioFormat = DictationRecorder.audioFormat
        try database.insert(record, audio: audio)
        imported += 1
      }
      try manager.moveItem(atPath: paths.legacyHistoryPath, toPath: paths.legacyHistoryPath + ".migrated")
      for path in [paths.legacyWavsDir, paths.legacyManifestPath] where manager.fileExists(atPath: path) {
        try manager.removeItem(atPath: path)
      }
      log("Imported \(imported) dictations into \(paths.databasePath)", "info")
    } catch {
      log("Could not import the dictation history \(paths.legacyHistoryPath): \(error)", "error")
    }
  }

  // MARK: Model

  private func loadModel() {
    log("Loading the dictation model", "info")
    transcriber.load(modelDir: paths.modelDir) { [weak self] result in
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

  /// Taps the dictation key, Escape and the edit key at the HID level, before any session-level tap. The dictation key
  /// is always swallowed; Escape and the edit key are swallowed while dictating, their release included.
  private func tapKey() {
    let callback: CGEventTapCallBack = { _, type, event, info in
      guard let info else {
        return Unmanaged.passUnretained(event)
      }
      let swallow = Unmanaged<DictationModule>.fromOpaque(info).takeUnretainedValue().handle(type: type, event: event)
      return swallow ? nil : Unmanaged.passUnretained(event)
    }
    let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue))
    guard
      let tap = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      log("Could not tap the dictation key, Accessibility is not granted", "warning")
      return
    }
    keyTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  /// Handles a key event on the main thread, the tap's run loop, returning whether to swallow it.
  private func handle(type: CGEventType, event: CGEvent) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let keyTap {
        CGEvent.tapEnable(tap: keyTap, enable: true)
      }
      return false
    }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let isDown = type == .keyDown
    if keyCode == Int64(settings.editKey) || keyCode == Self.escapeKeyCode {
      if isDown, recorder.isRecording {
        swallowing.insert(keyCode)
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
          let cancel = keyCode == Self.escapeKeyCode
          DispatchQueue.main.async { [weak self] in
            self?.latch = HoldKeyLatch()
            if cancel {
              self?.cancelRecording()
            } else {
              self?.stopRecording(edit: true)
            }
          }
        }
        return true
      }
      if swallowing.contains(keyCode) {
        if !isDown {
          swallowing.remove(keyCode)
        }
        return true
      }
      return false
    }
    guard keyCode == Int64(settings.key) else {
      return false
    }
    // The key is dictation's alone: an app never gets it, e.g. F3 starting a keyboard macro in Emacs.
    guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
      return true
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        return
      }
      if isDown {
        self.apply(self.latch.down(at: Date()))
        return
      }
      let action = self.latch.up(at: Date())
      self.apply(action)
      if action == .none {
        DispatchQueue.main.asyncAfter(deadline: .now() + self.latch.window + 0.05) { [weak self] in
          guard let self else {
            return
          }
          self.apply(self.latch.tapExpired(at: Date()))
        }
      }
    }
    return true
  }

  /// Starts recording on `pause`, the players' word for the key going down, and stops on `resume`.
  private func apply(_ action: HoldKeyLatch.Action) {
    switch action {
    case .pause:
      startRecording()
    case .resume:
      stopRecording(edit: false)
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
    return latch.latched
      ? "🎙️ Key again to paste, ⇥ to edit, Escape to cancel" : "🎙️ Release to paste, ⇥ to edit, Escape to cancel"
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
      let tail = TextTail.fitting(shown) { Alert.lines(of: $0) <= Self.previewLines }
      self.listening?.update(self.previewPrefix + "\n" + tail)
    }
  }

  /// Stops dictating, dropping what was recorded: nothing is transcribed, pasted or saved.
  private func cancelRecording() {
    guard recorder.isRecording else {
      return
    }
    _ = endRecording()
  }

  /// Stops recording, the preview and the players' pause, returning what was recorded.
  private func endRecording() -> [Float] {
    session += 1
    previewTimer?.invalidate()
    previewTimer = nil
    listening?.close()
    listening = nil
    let samples = recorder.stop()
    context.automation.run(action: "audio.releaseHoldPause")
    return samples
  }

  private func stopRecording(edit: Bool) {
    guard recorder.isRecording else {
      return
    }
    let samples = endRecording()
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

  /// Saves the dictation with its clip, encoded as FLAC, in the database: `nailgun dictation fine-tune` trains on it
  /// once `corrected`.
  private func save(clip: Clip, heard: String, pasted: String, corrected: String?) {
    let id = UUID().uuidString.lowercased()
    let record = DictationRecord(
      id: id, createdAt: ISO8601DateFormatter().string(from: Date()), duration: clip.duration, rawText: heard,
      pastedText: pasted, correctedText: corrected, app: clip.app, audioFormat: DictationRecorder.audioFormat)
    queue.async { [weak self] in
      do {
        guard let self else {
          return
        }
        try self.openDatabase().insert(record, audio: DictationRecorder.encode(clip.samples))
      } catch {
        self?.log("Could not save the dictation \(id): \(error)", "error")
      }
    }
  }

  /// Returns the replacements of the vocabulary snippets (`snippets.vocabulary.source`), read again when the file
  /// changes.
  private func replacements() -> DictationReplacements {
    guard let source = vocabularySource else {
      return DictationReplacements([])
    }
    let modified = (try? FileManager.default.attributesOfItem(atPath: source))?[.modificationDate] as? Date
    if let cached = vocabulary, cached.modified == modified {
      return cached.replacements
    }
    var loaded = DictationReplacements([])
    do {
      loaded = DictationReplacements(snippets: try SnippetLoader.loadFile(path: source).0.snippets)
    } catch {
      log("Could not read the vocabulary snippets of \(source): \(error)", "error")
    }
    vocabulary = (modified, loaded)
    return loaded
  }

  // MARK: Correction

  /// Asks what was actually said in the last dictation, starting from what the model heard, and saves it for
  /// `nailgun dictation fine-tune`.
  private func correctLast() {
    queue.async { [weak self] in
      guard let self else {
        return
      }
      let last = Result { try self.openDatabase().last() }
      DispatchQueue.main.async {
        switch last {
        case .success(let record?):
          self.promptCorrection(record)
        case .success(nil):
          Alert.show("Dictation - Nothing dictated yet")
        case .failure(let error):
          self.log("Could not read the dictation history: \(error)", "error")
          Alert.show("Dictation - Could not read the history (see logs)")
        }
      }
    }
  }

  /// Lists the dictations, latest first, like `nailgun dictation list`, the totals above them; the one picked is
  /// corrected.
  private func pick() {
    queue.async { [weak self] in
      guard let self else {
        return
      }
      let listed = Result { try self.openDatabase().listed() }
      let databaseBytes = DictationDatabase.fileBytes(path: self.paths.databasePath)
      DispatchQueue.main.async {
        switch listed {
        case .success(let rows):
          self.showPicker(rows.reversed(), databaseBytes: databaseBytes)
        case .failure(let error):
          self.log("Could not read the dictations: \(error)", "error")
          Alert.show("Dictation - Could not read the dictations (see logs)")
        }
      }
    }
  }

  private func showPicker(_ rows: [DictationDatabase.Listed], databaseBytes: Int64) {
    let totals = DictationListing.Totals(rows, databaseBytes: databaseBytes)
    let pickerRows = rows.enumerated().map { index, row in
      let record = row.record
      return PickerRow(
        text: (record.correctedText == nil ? "" : "✓ ") + (record.correctedText ?? record.rawText),
        subText: [
          DictationListing.time(record.createdAt, timeZone: .current), DictationListing.duration(record.duration),
          DictationListing.bytes(Int64(row.audioBytes)), record.correctedText.map { _ in "heard: " + record.rawText },
        ].compactMap { $0 }.joined(separator: "   ·   "), id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Dictations, ✓ the training data: pick one to correct it",
        rows: { query in
          FuzzyMatcher.rank(pickerRows, query: FuzzyQuery(query)) { $0.text + " " + ($0.subText ?? "") }.map(\.item)
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.promptCorrection(rows[row.id].record)
          }
        },
        message:
          "\(totals.dictations) dictations, \(DictationListing.duration(totals.seconds)) in "
          + "\(DictationListing.bytes(Int64(totals.audioBytes))); \(totals.training) for training, "
          + "\(DictationListing.duration(totals.trainingSeconds)); database \(DictationListing.bytes(databaseBytes))"))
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
    queue.async { [weak self] in
      guard let self else {
        return
      }
      let saved = Result { try self.openDatabase().correct(id: id, text: text) }
      DispatchQueue.main.async {
        switch saved {
        case .success(let count?):
          Alert.show("Dictation - Saved, \(count) clips to fine-tune on")
        case .success(nil):
          Alert.show("Dictation - Nothing saved: empty text")
        case .failure(let error):
          self.log("Could not save the correction of \(id): \(error)", "error")
          Alert.show("Dictation - Could not save the correction (see logs)")
        }
      }
    }
  }

  private func log(_ message: String, _ level: String) {
    context.log(message, level: level, logger: Self.name)
  }
}
