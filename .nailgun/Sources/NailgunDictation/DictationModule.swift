import AVFoundation
import AppKit
import NailgunAudio
import NailgunCore
import NailgunKit

/// Push-to-talk dictation with Parakeet TDT v3, which learns from its corrections: hold the `dictation.key` (F3 by
/// default) to dictate, or tap it twice to keep dictating until it is pressed again; Escape cancels it. What plays is
/// paused and the output muted meanwhile (unmuted after, unless it was muted before), and a text box shows the transcript live. Once the key is released the transcript, with the
/// replacements of the vocabulary snippets, is pasted into the focused app; ⏎ pastes it too, confirming it as what was
/// said, to train on; with `deleteWords` (⌥⌫ turns it on or off), ⌫ drops the last word shown, cutting the clip
/// before it. Any other key pressed while dictating, e.g. Tab, but a shortcut with ⌘ or ⌃, or a click on the
/// box stops it and makes the box an editor: ⏎ pastes its text and saves it as what was said, as typed or confirmed
/// unchanged, so `nailgun dictation fine-tune` trains on the clip; Escape pastes nothing. What the model heard goes to
/// the database with the clip, kept once what was said is saved, else while it is one of the latest `keepClips`
/// dictations, and what is pasted to the clipboard history's Dictations tab; `dictation.correctLast` and
/// `dictation.pick` edit what was said of a past one with its clip.
package final class DictationModule: Module {
  package static let name = "dictation"
  /// Recordings shorter than this, in seconds, are dropped, e.g. a key tapped once by mistake, which records until
  /// the latch's double tap window is over.
  private static let minimumSeconds = 0.6
  private static let escapeKeyCode: Int64 = 53
  /// Return and the keypad's Enter: while dictating, they paste the transcript as what was said, where any other key
  /// opens the editor.
  private static let returnKeyCodes: Set<Int64> = [36, 76]
  /// Delete (⌫): while dictating, it drops the last word, cutting the clip before it, when `deleteWords` is on; ⌥⌫
  /// turns it on or off.
  private static let deleteKeyCode: Int64 = 51
  /// C: ⌥C, while dictating, goes through the casings of its first word, see `Casing`.
  private static let casingKeyCode: Int64 = 8
  /// N: ⌥N, while dictating, goes through the ways of writing numbers, see `DictationNumbers`.
  private static let numbersKeyCode: Int64 = 45
  /// S: ⌥S, while dictating, goes through the ways of writing words in capitals, see `DictationSpelling`.
  private static let spellingKeyCode: Int64 = 1

  /// Seconds between the transcriptions of the live preview.
  private static let previewSeconds = 0.8

  private let context: ModuleContext
  private var settings: DictationSettings
  private let paths: DictationPaths
  /// Opened on `queue` once needed, only used there.
  private var database: DictationDatabase?
  private let recorder = DictationRecorder()
  private let transcriber = DictationTranscriber()
  /// Plays a clip picked in `dictation.pick`, `playing` its dictation's id.
  private var player: AVAudioPlayer?
  private var playing: String?
  /// Serial queue of the database.
  private let queue = DispatchQueue(label: "nailgun.dictation", qos: .userInitiated)
  private var keyTap: CFMachPort?
  private var latch = HoldKeyLatch()
  /// The keys that went down while dictating, so their release is swallowed too.
  private var swallowing = Set<Int64>()
  /// The snippet file of the vocabulary, see `replacements`.
  private var vocabularySource: String?
  /// The words the model is biased toward, `snippets.vocabulary.words`.
  private var vocabularyWords: [String] = []
  private var vocabulary: (modified: Date?, replacements: DictationReplacements)?
  private let editor = DictationEditor()
  private var previewTimer: Timer?
  /// Whether a preview transcription is running, so they never pile up.
  private var previewing = false
  /// Bumped when a recording stops, so a late preview of it is dropped.
  private var session = 0
  /// Bumped when the clip is cut before a word, so a preview of the clip before is dropped.
  private var cuts = 0
  /// Whether the last word is being dropped, see `deleteLastWord`.
  private var deleting = false
  /// The ⌫ pressed while a word was being dropped, each dropping the word before once done.
  private var pendingDeletes = 0
  /// Steadies the live transcript, which each preview rewrites.
  private var stabilizer = DictationStabilizer()
  /// The words ⌫ kept, fixed, and where the segment transcribed again starts, see `DictationTake`.
  private var take = DictationTake()
  /// The transcript of the segment shown, steadied by `stabilizer`, after the fixed words.
  private var segmentText = ""
  /// The casing of the first word, `automatic` until ⌥C changes it for the dictation.
  private var casing = DictationCasingMode.automatic
  /// How numbers are written, `dictation.numbers` until ⌥N changes it for the dictation.
  private var numbers = DictationNumbers.heard
  /// Whether words in capitals are lowercased, `dictation.spelling` until ⌥S changes it for the dictation.
  private var spelling = DictationSpelling.automatic
  /// Whether the dictation goes to one of the `commandLineApps`.
  private var commandLine = false
  /// The text before the cursor of the app the dictation goes to, nil when it does not expose it.
  private var textBefore: String?
  /// The picker dictated into, with its query before the dictation, nil when dictating into the text box.
  private var pickerTarget: (id: UUID, base: String)?
  /// Whether the players stay paused until the picker dictated into closes, its dictation over but not its prompt.
  private var pauseHeldForPicker = false
  /// The query last dictated into the picker, so the final transcript does not replace what was typed since.
  private var pickerQuery = ""
  /// The options picked in `dictation.options` (and ⌥⌫) over those of `nailgun.yaml`, by option name, kept as the
  /// `dictation-options` document of the `NailgunStore`.
  private var overrides: [String: String] = [:]
  /// The JSON file they were kept in before the store, imported once.
  private static let legacyOverridesPath = Paths.expand("~/.local/share/nailgun/dictation-options.json")
  /// The options: `nailgun.yaml`'s, with `overrides`.
  private var options: DictationOptions {
    DictationOptions.applying(overrides, to: DictationOptions(settings: settings))
  }
  /// Whether ⌫ drops the last word while dictating.
  private var deleteWords: Bool { options.deleteWords }

  package init(context: ModuleContext) {
    self.context = context
    settings = context.settings.value("dictation", as: DictationSettings.self) ?? DictationSettings()
    paths = DictationPaths(dataDir: settings.dataDir)
    overrides = Self.readOverrides()
    readVocabulary()
    applySpeechCheck()
    transcriber.onDropped = { [weak self] text in
      self?.log("Dropped \"\(text)\": no voice in the clip (dictation.speechThreshold)", "info")
    }
  }

  /// Reads `snippets.vocabulary` of nailgun.yaml again, its replacements then read again when next pasting.
  private func readVocabulary() {
    let config = (try? SnippetsConfig.read(path: SnippetsConfig.defaultPath))?.vocabulary
    if config?.source != vocabularySource {
      vocabulary = nil
    }
    vocabularySource = config?.source
    vocabularyWords = config?.words ?? []
  }

  package func start() {
    context.automation.register("dictation.confirmLast") { [weak self] _ in self?.confirmLast() }
    context.automation.register("dictation.correctLast") { [weak self] _ in self?.correctLast() }
    context.automation.register("dictation.pick") { [weak self] _ in self?.pick() }
    context.automation.register("dictation.vocabulary") { [weak self] _ in self?.showVocabulary() }
    context.automation.register("dictation.reloadModel") { [weak self] _ in self?.loadModel() }
    context.automation.register("dictation.toggle") { [weak self] _ in self?.toggle() }
    context.automation.register("dictation.options") { [weak self] _ in self?.pickOption() }
    context.automation.register("dictation.input") { _ in
      Alert.show("🎙 Dictation input: " + DictationInput.summary(AudioDevices.dictationInput), seconds: 4)
    }
    guard settings.enabled else {
      return
    }
    context.settings.onChange { [weak self] in
      guard let self else {
        return
      }
      let reread = self.context.settings.value("dictation", as: DictationSettings.self) ?? DictationSettings()
      self.settings.deleteWords = reread.deleteWords
      self.settings.casing = reread.casing
      self.settings.numbers = reread.numbers
      self.settings.spelling = reread.spelling
      self.settings.quotes = reread.quotes
      self.settings.speechThreshold = reread.speechThreshold
      self.settings.replacePasted = reread.replacePasted
      self.applySpeechCheck()
      let words = self.vocabularyWords
      self.readVocabulary()
      if self.vocabularyWords != words {
        self.transcriber.setWords(self.vocabularyWords)
        self.log("Biased the dictation model toward \(self.vocabularyWords.count) vocabulary words", "info")
      }
    }
    AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
      if !granted {
        self?.log("Microphone access is not granted to Nailgun, dictation cannot record", "warning")
      }
    }
    editor.onClick = { [weak self] in self?.beginEdit() }
    watchPickers()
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
    readVocabulary()
    let words = vocabularyWords
    transcriber.load(modelDir: paths.modelDir, words: words) { [weak self] result in
      switch result {
      case .success(let description):
        self?.log(
          "Loaded the \(description), biased toward \(words.count) vocabulary words"
            + (DictationNumberWriter.isAvailable ? "" : "; without NeMo, dictation.numbers writes them as heard"),
          "info")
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
    if keyCode != Int64(settings.key), pickerTarget != nil, recorder.isRecording {
      // Dictating into a picker: its keys go to it, typing there stopping the dictation (see `watchPickers`).
      return false
    }
    if keyCode != Int64(settings.key) {
      let shortcut = !event.flags.intersection([.maskCommand, .maskControl]).isEmpty
      if isDown, recorder.isRecording, !shortcut {
        swallowing.insert(keyCode)
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let option = event.flags.contains(.maskAlternate)
        if !repeated || keyCode == Self.deleteKeyCode || keyCode == Self.casingKeyCode
          || keyCode == Self.numbersKeyCode || keyCode == Self.spellingKeyCode
        {
          DispatchQueue.main.async { [weak self] in
            guard let self else {
              return
            }
            // ⌫ and ⌥⌫ keep dictating, so the dictation key held is still released to paste.
            if keyCode == Self.deleteKeyCode, option {
              if !repeated {
                self.toggleDeleteWords()
              }
              return
            }
            if keyCode == Self.casingKeyCode, option {
              if !repeated {
                self.casing = self.casing.next
                self.showLive(self.take.text(self.segmentText))
                self.editor.setHint(self.previewPrefix)
              }
              return
            }
            if keyCode == Self.numbersKeyCode, option {
              if !repeated {
                self.numbers = self.numbers.next
                self.showLive(self.take.text(self.segmentText))
                self.editor.setHint(self.previewPrefix)
              }
              return
            }
            if keyCode == Self.spellingKeyCode, option {
              if !repeated {
                self.spelling = self.spelling.next
                self.showLive(self.take.text(self.segmentText))
                self.editor.setHint(self.previewPrefix)
              }
              return
            }
            if keyCode == Self.deleteKeyCode, self.deleteWords {
              self.deleteLastWord()
              return
            }
            guard !repeated else {
              return
            }
            self.latch = HoldKeyLatch()
            if keyCode == Self.escapeKeyCode {
              self.cancelRecording()
            } else if Self.returnKeyCodes.contains(keyCode) {
              self.stopRecording(confirmed: true)
            } else {
              self.beginEdit()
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
      stopRecording()
    case .none:
      if latch.latched, recorder.isRecording {
        showHint()
      }
    }
  }

  /// Starts dictating, or stops and transcribes when dictating, e.g. from a hotkey.
  private func toggle() {
    if recorder.isRecording {
      stopRecording()
    } else {
      startRecording()
    }
  }

  /// The hint shown until the microphone delivers its first audio, then the keys (`showHint`) with 🎙️: words said
  /// before are not heard.
  private static let openingHint = "⏳ Opening the microphone… speak once 🎙️ shows"

  private var previewPrefix: String {
    let paste = latch.latched ? "Key again to paste" : "Release to paste"
    let delete = deleteWords ? "⌫ drop a word (⌥⌫ off)" : "⌥⌫ turn ⌫ on"
    let casing: String
    switch self.casing {
    case .automatic: casing = commandLine ? "auto, command line" : "auto"
    case .commandLine, .heard: casing = self.casing.label
    }
    return
      "🎙️ \(paste) · ⏎ paste as right, to train on · \(delete) · ⌥C casing: \(casing) · ⌥N numbers: \(numbers.label)"
      + " · ⌥S capitals: \(spellingLabel)"
      + " · other keys or a click edit"
      + " · ⎋ cancel"
  }

  /// How the hint shows `spelling`, telling whether `automatic` lowercases here.
  private var spellingLabel: String {
    guard spelling == .automatic else {
      return spelling.label
    }
    return commandLine ? "auto, lowercased" : "auto, as heard"
  }

  /// Shows the live transcript `text`: in the picker dictated into, after its query, else in the text box, cased.
  private func showLive(_ text: String) {
    guard let pickerTarget else {
      editor.setText(cased(text))
      return
    }
    pickerQuery = DictationTake.joined(pickerTarget.base, text)
    Picker.shared.setDictated(pickerQuery, id: pickerTarget.id)
  }

  /// Shows the keys of the dictation: in the picker dictated into, above its rows, else in the text box.
  private func showHint() {
    guard let pickerTarget else {
      editor.setHint(previewPrefix)
      return
    }
    let stop = latch.latched ? "the key again stops it" : "release to stop"
    Picker.shared.setDictationStatus("🎙️ Listening, \(stop) · typing stops it · ⎋ closes", id: pickerTarget.id)
  }

  /// Dictates into the pickers (see `PickerDictation`): one opting in starts listening as it opens, latched, as after
  /// a double tap; typing into it stops the dictation, keeping what was dictated, and closing it cancels it.
  private func watchPickers() {
    Picker.shared.onShown = { [weak self] request in
      guard let self, request.dictation == .listening, !self.recorder.isRecording, !self.editor.isEditing,
        self.transcriber.isLoaded
      else {
        return
      }
      self.latch = HoldKeyLatch()
      self.latch.latch()
      self.startRecording()
    }
    Picker.shared.onClosed = { [weak self] in
      guard let self else {
        return
      }
      if self.pickerTarget != nil, self.recorder.isRecording {
        self.latch = HoldKeyLatch()
        self.cancelRecording()
      }
      if self.pauseHeldForPicker {
        self.pauseHeldForPicker = false
        self.context.automation.run(action: "media.releaseHoldPause")
      }
    }
    Picker.shared.onTyped = { [weak self] in
      guard let self, self.pickerTarget != nil, self.recorder.isRecording else {
        return
      }
      self.latch = HoldKeyLatch()
      self.stopRecording()
    }
  }

  /// Notes the app the dictation goes to, and reads the text before its cursor in the background, for `cased`.
  private func readCasingContext() {
    casing = options.casing
    numbers = options.numbers
    spelling = options.spelling
    textBefore = nil
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    commandLine = settings.commandLineApps.contains(app)
    guard !commandLine else {
      return
    }
    let current = session
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let before = FocusedText.before()
      DispatchQueue.main.async {
        guard let self, current == self.session else {
          return
        }
        self.textBefore = before
      }
    }
  }

  /// Returns `text` with its first word cased as `casing` says: in the `commandLineApps` lowercased, elsewhere
  /// capitalized only when the text before the cursor, when the app exposes it, starts a sentence; the vocabulary words
  /// keep their case.
  private func cased(_ text: String) -> String {
    var text = DictationNumberWriter.write(text, as: numbers)
    if options.quotes {
      text = DictationQuotes.apply(text)
    }
    text = DictationSpelling.apply(
      text, lowercaseCapitals: spelling.lowercasesCapitals(commandLine: commandLine), keep: Set(vocabularyWords))
    let capitalize: Bool?
    switch casing {
    case .commandLine: capitalize = false
    case .heard: capitalize = nil
    case .automatic:
      if commandLine {
        capitalize = false
      } else if let textBefore {
        capitalize = DictationCasing.startsSentence(after: textBefore) ? nil : false
      } else {
        capitalize = nil
      }
    }
    return DictationCasing.apply(text, capitalize: capitalize, keep: Set(vocabularyWords))
  }

  /// Turns dropping words with ⌫ on or off, as the options picker does, telling which in the hint.
  private func toggleDeleteWords() {
    change(.deleteWords)
    editor.setHint(previewPrefix)
    log("⌫ \(deleteWords ? "drops the last word" : "opens the editor") while dictating", "info")
  }

  // MARK: Options

  /// Lists the options with their values: the one picked turns to its next value, kept over `nailgun.yaml`'s until
  /// reset, then the list shows again.
  private func pickOption(highlighting highlighted: DictationOptions.Option? = nil) {
    let current = options
    let all = DictationOptions.Option.allCases
    var rows = all.enumerated().map { index, option in
      PickerRow(
        text: "\(option.title): \(current.label(option))",
        subText: overrides[option.rawValue] == nil ? "as in nailgun.yaml" : "changed here, over nailgun.yaml", id: index
      )
    }
    if !overrides.isEmpty {
      rows.append(PickerRow(text: "Reset to nailgun.yaml", subText: nil, id: all.count))
    }
    let first = highlighted.flatMap(all.firstIndex(of:)) ?? 0
    let ordered = Array(rows[first...]) + Array(rows[..<first])
    Picker.shared.show(
      PickerRequest(
        placeholder: "Dictation options: ⏎ turns the one picked to its next value",
        rows: { query in FuzzyMatcher.rank(ordered, query: FuzzyQuery(query)) { $0.text }.map(\.item) },
        onChoose: { [weak self] row, _ in
          guard let self, let row else {
            return
          }
          guard row.id < all.count else {
            self.overrides = [:]
            self.saveOverrides()
            self.pickOption()
            return
          }
          self.change(all[row.id])
          self.pickOption(highlighting: all[row.id])
        }))
  }

  /// Turns `option` to its next value, kept over `nailgun.yaml`'s in the store.
  private func change(_ option: DictationOptions.Option) {
    let base = DictationOptions(settings: settings)
    overrides = DictationOptions.overrides(options.changing(option), from: base)
    saveOverrides()
    log("Dictation option \(option.rawValue): \(options.value(option))", "info")
  }

  private func saveOverrides() {
    applySpeechCheck()
    do {
      try NailgunStore().write("dictation-options", overrides)
    } catch {
      log("Could not save the dictation options: \(error)", "error")
    }
  }

  private static func readOverrides() -> [String: String] {
    return (try? NailgunStore())?.read(
      "dictation-options", as: [String: String].self, legacy: legacyOverridesPath) ?? [:]
  }

  /// Gives the transcriber the speech threshold of the options: `dictation.speechThreshold`, 0 when the check is off.
  private func applySpeechCheck() {
    let configured = settings.speechThreshold > 0 ? settings.speechThreshold : DictationSpeech.defaultThreshold
    transcriber.speechThreshold = options.speechCheck ? configured : 0
  }

  // MARK: Recording

  private func startRecording() {
    guard !recorder.isRecording, !editor.isEditing else {
      return
    }
    guard transcriber.isLoaded else {
      Alert.show("Dictation - The model is still loading")
      return
    }
    do {
      let current = session
      recorder.onFirstAudio = { [weak self] in
        guard let self, self.session == current, self.recorder.isRecording else {
          return
        }
        self.showHint()
      }
      try recorder.start()
      markBusy(true)
      context.automation.run(action: "audio.holdMute")
      context.automation.run(action: "media.holdPause")
      stabilizer = DictationStabilizer()
      take = DictationTake()
      segmentText = ""
      readCasingContext()
      if let id = Picker.shared.dictationTarget {
        pickerTarget = (id, Picker.shared.shownQuery ?? "")
        pickerQuery = Picker.shared.shownQuery ?? ""
        Picker.shared.setDictationStatus(Self.openingHint, id: id)
      } else {
        pickerTarget = nil
        editor.setText("")
        editor.showLive(hint: Self.openingHint)
      }
      previewTimer = Timer.scheduledTimer(withTimeInterval: Self.previewSeconds, repeats: true) { [weak self] _ in
        self?.preview()
      }
    } catch {
      log("Could not start recording: \(error)", "error")
      Alert.show("Dictation - Could not record (see logs)")
    }
  }

  /// Transcribes what was recorded so far into the text box, as heard: the replacements are only applied once pasted.
  /// Only the segment after the last cut is transcribed, after the words ⌫ fixed.
  private func preview() {
    guard recorder.isRecording, !previewing else {
      return
    }
    let samples = segment(of: recorder.snapshot())
    guard Double(samples.count) / DictationRecorder.sampleRate >= Self.minimumSeconds else {
      return
    }
    previewing = true
    let current = (session, cuts)
    transcriber.transcribe(samples) { [weak self] result in
      guard let self else {
        return
      }
      self.previewing = false
      guard current == (self.session, self.cuts), case .success(let text) = result, !text.isEmpty else {
        return
      }
      self.segmentText = self.stabilizer.update(text)
      self.showLive(self.take.text(self.segmentText))
    }
  }

  /// Returns the samples of the segment, those after the last cut, of `samples`.
  private func segment(of samples: [Float]) -> [Float] {
    return Array(samples.dropFirst(Int(take.segmentStart * DictationRecorder.sampleRate)))
  }

  /// Transcribes the segment of `samples` with the words fixed before it, as the whole dictation, the way the text box
  /// shows it: through the stabilizer of the previews (`DictationStabilizer.final`), so the words it kept are pasted as
  /// they were shown, only those after them coming from this last transcription, unless it does not start with them,
  /// then pasted as it is. A segment too short to hold a word is not transcribed, the model
  /// making one up from silence: what was shown of it is kept.
  private func transcribeTake(_ samples: [Float], completion: @escaping (Result<String, Error>) -> Void) {
    let take = take
    let stabilizer = stabilizer
    let shown = segmentText
    let samples = segment(of: samples)
    guard Double(samples.count) / DictationRecorder.sampleRate >= Self.minimumSeconds else {
      completion(.success(take.text(shown)))
      return
    }
    transcriber.transcribe(samples) { result in
      completion(result.map { $0.isEmpty ? take.text(shown) : take.text(stabilizer.final($0)) })
    }
  }

  /// Drops the last word shown, to take back a mistake, not to train on, the recording going on: the clip is cut in
  /// the silence before it (see `DictationWords.cut`), and the words kept are fixed (see `DictationTake`), so the
  /// model only hears what comes after them, no preview rewriting them. A word of the segment shown is found in a new
  /// transcription of the segment; once none is shown, each ⌫ drops a fixed word, at once.
  private func deleteLastWord() {
    guard recorder.isRecording else {
      return
    }
    guard !deleting else {
      pendingDeletes += 1
      return
    }
    guard !segmentText.isEmpty else {
      if let seconds = take.dropLastFixed() {
        cutClip(at: seconds)
      }
      return
    }
    deleting = true
    let current = session
    let shown = segmentText
    transcriber.transcribeTimed(segment(of: recorder.snapshot())) { [weak self] result in
      guard let self else {
        return
      }
      self.deleting = false
      guard current == self.session, self.recorder.isRecording else {
        return
      }
      switch result {
      case .success(let heard):
        if let cut = DictationWords.cut(dropping: shown, heard: heard.tokens) {
          self.cutClip(at: self.take.keep(cut))
        }
      case .failure(let error):
        self.log("Could not find the last word to drop: \(error)", "error")
      }
      if self.pendingDeletes > 0 {
        self.pendingDeletes -= 1
        self.deleteLastWord()
      }
    }
  }

  /// Cuts the clip at `seconds`, where the segment starts again, showing the fixed words alone until the next preview.
  private func cutClip(at seconds: Double) {
    recorder.truncate(to: Int(seconds * DictationRecorder.sampleRate))
    cuts += 1
    stabilizer = DictationStabilizer()
    segmentText = ""
    showLive(take.text(""))
  }

  /// Stops dictating, dropping what was recorded: nothing is transcribed, pasted or saved.
  private func cancelRecording() {
    guard recorder.isRecording else {
      return
    }
    _ = endRecording()
    editor.close()
    markBusy(false)
  }

  /// Marks a dictation as under way, from its recording to its paste, so a rebuild waits for it before restarting the
  /// daemon; the editor marks itself while it edits.
  private func markBusy(_ busy: Bool) {
    PromptMarker.set("dictation", busy: busy)
  }

  /// Stops recording, the preview and the players' pause, kept while the picker dictated into is open, returning
  /// what was recorded.
  private func endRecording() -> [Float] {
    session += 1
    pendingDeletes = 0
    if let pickerTarget {
      Picker.shared.setDictationStatus(nil, id: pickerTarget.id)
    }
    pauseHeldForPicker = pickerTarget != nil && Picker.shared.shownPlaceholder != nil
    pickerTarget = nil
    previewTimer?.invalidate()
    previewTimer = nil
    let samples = recorder.stop()
    context.automation.run(action: "audio.releaseHoldMute")
    if !pauseHeldForPicker {
      context.automation.run(action: "media.releaseHoldPause")
    }
    return samples
  }

  /// Stops dictating, then pastes the transcript, saved as what was said when `confirmed`, e.g. with ⏎, so
  /// `nailgun dictation fine-tune` trains on it.
  private func stopRecording(confirmed: Bool = false) {
    guard recorder.isRecording else {
      return
    }
    let target = pickerTarget
    let samples = endRecording()
    editor.close()
    guard let clip = Clip(samples) else {
      markBusy(false)
      return
    }
    if let target {
      finishPicker(target, samples: samples, clip: clip)
      return
    }
    let released = Date()
    let previewRunning = previewing
    transcribeTake(samples) { [weak self] result in
      guard let self else {
        return
      }
      defer { self.markBusy(false) }
      switch result {
      case .success(let text) where text.isEmpty:
        Alert.show("Dictation - Nothing heard")
      case .success(let text):
        let transcribed = Date().timeIntervalSince(released)
        self.paste(text: self.cased(text), clip: clip, corrected: confirmed ? text : nil, heard: text)
        self.logLag(
          clip: clip, transcribed: transcribed, pasted: Date().timeIntervalSince(released),
          previewRunning: previewRunning)
      case .failure(let error):
        self.log("Could not transcribe: \(error)", "error")
        Alert.show("Dictation - Could not transcribe (see logs)")
      }
    }
  }

  /// Logs where the time went from the key's release to the paste, its ⌘V sent 0.02 s later.
  private func logLag(clip: Clip, transcribed: Double, pasted: Double, previewRunning: Bool) {
    let timings = transcriber.lastTimings
    let seconds = { (value: Double) in String(format: "%.2f s", value) }
    log(
      "Pasted \(seconds(clip.duration)) of dictation \(seconds(pasted)) after the release: "
        + "transcribed in \(seconds(transcribed)) (waiting for the model \(seconds(timings.queued))"
        + (previewRunning ? ", behind a preview" : "") + ", decoding \(seconds(timings.decoding)), "
        + "voice check alongside \(seconds(timings.voiceCheck))), "
        + "then \(seconds(pasted - transcribed)) to paste",
      "info")
  }

  /// Puts the whole transcript of the dictation into the query of the picker dictated into, unless it was typed into
  /// or closed since, then saves the dictation, nothing pasted.
  private func finishPicker(_ target: (id: UUID, base: String), samples: [Float], clip: Clip) {
    let shown = pickerQuery
    transcribeTake(samples) { [weak self] result in
      guard let self else {
        return
      }
      defer { self.markBusy(false) }
      guard case .success(let text) = result, !text.isEmpty else {
        return
      }
      let query = DictationTake.joined(target.base, self.replacements().apply(to: text))
      if Picker.shared.dictationTarget == target.id, Picker.shared.shownQuery == shown {
        Picker.shared.setDictated(query, id: target.id)
      }
      self.save(clip: clip, heard: text, pasted: query, corrected: nil)
    }
  }

  /// Stops dictating and makes the text box an editor of the transcript, replaced by the transcript of the whole clip
  /// unless typed into first. ⏎ pastes the text and saves it as what was said: typed, it corrects the model; as it
  /// is, it confirms it. ⌥⏎ pastes it, saving the clip without what was said, e.g. a prompt edited beyond what was
  /// said. Escape pastes nothing and saves the clip without what was said.
  private func beginEdit() {
    guard recorder.isRecording else {
      return
    }
    latch = HoldKeyLatch()
    let samples = endRecording()
    defer { markBusy(false) }
    guard let clip = Clip(samples) else {
      editor.close()
      return
    }
    let editing = session
    var heard = editor.text
    let hint = "⏎ pastes it and trains on it, edited or not · ⌥⏎ pastes it only · Escape drops it"
    editor.onSubmit = { [weak self] text in
      let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if said.isEmpty {
        self?.save(clip: clip, heard: heard, pasted: "", corrected: nil)
      } else {
        self?.paste(text: said, clip: clip, corrected: said, heard: heard)
      }
    }
    editor.onPasteOnly = { [weak self] text in
      let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if said.isEmpty {
        self?.save(clip: clip, heard: heard, pasted: "", corrected: nil)
      } else {
        self?.paste(text: said, clip: clip, corrected: nil, heard: heard)
      }
    }
    editor.onCancel = { [weak self] in
      self?.save(clip: clip, heard: heard, pasted: "", corrected: nil)
    }
    editor.beginEditing(hint: "Transcribing the whole clip… " + hint)
    transcribeTake(samples) { [weak self] result in
      guard let self, editing == self.session, self.editor.isEditing else {
        return
      }
      switch result {
      case .success(let text):
        heard = text
        if !self.editor.isEdited {
          self.editor.setText(self.cased(text))
        }
        self.editor.setHint(hint)
      case .failure(let error):
        self.log("Could not transcribe: \(error)", "error")
        self.editor.setHint("Could not transcribe the whole clip (see logs) · " + hint)
      }
    }
  }

  /// A recording: its 16 kHz samples, its seconds and the bundle identifier of the app it goes to.
  private struct Clip {
    var samples: [Float]
    var duration: Double
    var app: String?

    /// Returns nil for a recording too short to keep, see `minimumSeconds`.
    init?(_ samples: [Float]) {
      duration = Double(samples.count) / DictationRecorder.sampleRate
      guard duration >= DictationModule.minimumSeconds else {
        return nil
      }
      self.samples = samples
      app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
  }

  /// Pastes `text` with its replacements, adds it to the clipboard history's Dictations tab, then saves the
  /// dictation.
  private func paste(text: String, clip: Clip, corrected: String?, heard: String? = nil) {
    let pasted = replacements().apply(to: text)
    Pasteboard.paste(RenderedSnippet(text: pasted), pasteDelay: 0.1, restoreDelay: 0.5)
    context.clipboard.recordBelowLatest(ClipboardEntry(text: pasted, date: Date(), app: clip.app, dictated: true))
    save(clip: clip, heard: heard ?? text, pasted: pasted, corrected: corrected)
  }

  /// Saves the dictation in the database with its clip encoded as FLAC, so it can still be corrected, and drops the clip
  /// of the dictations before it without what was said. `nailgun dictation fine-tune` trains on it once `corrected`,
  /// what was said, edited or confirmed.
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
        let database = try self.openDatabase()
        try database.insert(record, audio: DictationRecorder.encode(clip.samples))
        try database.dropClips(keeping: self.settings.keepClips)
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

  /// Shows the vocabulary in the picker, as `nailgun dictation vocabulary` prints it: the words, then the
  /// replacements; choosing one opens the file it comes from.
  private func showVocabulary() {
    let vocabulary: DictationVocabulary
    do {
      guard let loaded = try DictationVocabulary.load(SnippetsConfig.read(path: SnippetsConfig.defaultPath)) else {
        Alert.show("Dictation - No snippets.vocabulary in nailgun.yaml")
        return
      }
      vocabulary = loaded
    } catch {
      log("Could not read the dictation vocabulary: \(error)", "error")
      Alert.show("Dictation - Could not read the vocabulary (see logs)")
      return
    }
    let words = vocabulary.words.map { ($0, "Biased toward when decoding · nailgun.yaml", Settings.publicPath) }
    let replacements = vocabulary.replacements.words.map {
      (
        "\($0.word) → \($0.replacement)", "Replaced when pasting · " + Paths.abbreviate(vocabulary.source ?? ""),
        vocabulary.source ?? Settings.publicPath
      )
    }
    let entries = words + replacements
    let rows = entries.enumerated().map { PickerRow(text: $1.0, subText: $1.1, id: $0) }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Dictation vocabulary (\(words.count) words, \(replacements.count) replacements)",
        rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
        onChoose: { row, _ in
          if let row {
            NSWorkspace.shared.open(URL(fileURLWithPath: entries[row.id].2))
          }
        }))
  }

  // MARK: Correction

  /// Asks what was actually said in the last dictation with its clip, starting from what was saved, and saves it for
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
          self.promptCorrection(record, replacing: true)
        case .success(nil):
          Alert.show("Dictation - Nothing dictated yet")
        case .failure(let error):
          self.log("Could not read the dictation history: \(error)", "error")
          Alert.show("Dictation - Could not read the history (see logs)")
        }
      }
    }
  }

  /// Saves the last dictation as heard right, once pasted, so `nailgun dictation fine-tune` trains on it as it is.
  private func confirmLast() {
    queue.async { [weak self] in
      guard let self else {
        return
      }
      let last = Result { try self.openDatabase().last() }
      DispatchQueue.main.async {
        switch last {
        case .success(let record?) where record.correctedText != nil:
          Alert.show("Dictation - Already saved as: \(record.correctedText ?? "")")
        case .success(let record?):
          self.saveCorrection(id: record.id, text: record.rawText)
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

  /// Plays the clip of `record`, or stops it when it is the one playing.
  private func play(_ record: DictationRecord) {
    if let player, player.isPlaying, playing == record.id {
      player.stop()
      self.player = nil
      return
    }
    queue.async { [weak self] in
      guard let self else {
        return
      }
      do {
        guard let audio = try self.openDatabase().audio(id: record.id) else {
          DispatchQueue.main.async { Alert.show("Dictation - Its clip was not kept") }
          return
        }
        let path = (NSTemporaryDirectory() as NSString).appendingPathComponent(
          "nailgun-dictation.\(record.audioFormat)")
        try audio.write(to: URL(fileURLWithPath: path))
        DispatchQueue.main.async {
          do {
            self.player?.stop()
            let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            player.play()
            self.player = player
            self.playing = record.id
          } catch {
            self.log("Could not play the clip of \(record.id): \(error)", "error")
            Alert.show("Dictation - Could not play its clip (see logs)")
          }
        }
      } catch {
        self.log("Could not read the clip of \(record.id): \(error)", "error")
      }
    }
  }

  private func showPicker(_ rows: [DictationDatabase.Listed], databaseBytes: Int64) {
    let totals = DictationListing.Totals(rows, databaseBytes: databaseBytes)
    let pickerRows = rows.enumerated().map { index, row in
      let record = row.record
      return PickerRow(
        text: (row.isTraining ? "✓ " : "") + (record.correctedText ?? record.rawText),
        subText: [
          DictationListing.time(record.createdAt, timeZone: .current), DictationListing.duration(record.duration),
          row.hasAudio ? DictationListing.bytes(Int64(row.audioBytes)) : "no clip kept",
          record.correctedText.map { _ in "heard: " + record.rawText },
        ].compactMap { $0 }.joined(separator: "   ·   "), id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Dictations, ✓ the training data: pick one with its clip to correct it",
        rows: { query in
          FuzzyMatcher.rank(pickerRows, query: FuzzyQuery(query)) { $0.text + " " + ($0.subText ?? "") }.map(\.item)
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          if rows[row.id].hasAudio {
            self?.promptCorrection(rows[row.id].record)
          } else {
            Alert.show("Dictation - Its clip was not kept, later ones replaced it: nothing to train on")
          }
        },
        message:
          "⌘P plays the clip, ⏎ corrects what was said · \(totals.dictations) dictations, \(DictationListing.duration(totals.seconds)) in "
          + "\(DictationListing.bytes(Int64(totals.audioBytes))); \(totals.training) for training, "
          + "\(DictationListing.duration(totals.trainingSeconds)); database \(DictationListing.bytes(databaseBytes))",
        keyActions: [
          PickerKeyAction(
            key: "p", modifiers: .command, applies: { rows[$0.id].hasAudio },
            run: { [weak self] row in self?.play(rows[row.id].record) }, keepsOpen: true)
        ]))
  }

  /// Edits what was said in a past dictation, from what the model heard: ⏎ saves it for
  /// `nailgun dictation fine-tune`.
  /// Edits what was said of `record`, saved to train on; `replacing` what it pasted, see `replacePasted`.
  private func promptCorrection(_ record: DictationRecord, replacing: Bool = false) {
    guard !recorder.isRecording, !editor.isEditing else {
      return
    }
    editor.onSubmit = { [weak self] text in
      self?.saveCorrection(id: record.id, text: text)
      if replacing {
        self?.replacePasted(record, with: text)
      }
    }
    editor.onPasteOnly = nil
    editor.onCancel = nil
    editor.showEditing(
      record.correctedText ?? record.rawText,
      hint: "What you said, word for word (\(DictationListing.duration(record.duration)) clip) · ⏎ saves it to "
        + "train on · Escape drops it")
  }

  /// Replaces what `record` pasted with `text`, its replacements applied and cased as it was, when
  /// `dictation.replacePasted` is on and the app it went to is in front: selected through Accessibility when it is
  /// right before the cursor, else erased with ⌫ in the `commandLineApps`, which do not expose it; else left alone.
  private func replacePasted(_ record: DictationRecord, with text: String) {
    let pasted = record.pastedText
    let replacement = replacements().apply(to: DictationCasing.matching(pasted, text))
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    guard options.replacePasted, !pasted.isEmpty, replacement != pasted, let app, app == record.app else {
      return
    }
    let commandLine = settings.commandLineApps.contains(app)
    // After the editor closes, its panel never having taken the focus from the app.
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.15) { [weak self] in
      let selected = !commandLine && FocusedText.selectBefore(pasted)
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        guard selected || commandLine else {
          Alert.show("Dictation - Saved; what was pasted is no longer before the cursor, left as it is")
          return
        }
        if commandLine {
          KeyPoster.press(KeyPoster.delete, count: pasted.count)
        }
        Pasteboard.paste(RenderedSnippet(text: replacement), pasteDelay: 0.1, restoreDelay: 0.5)
        self.context.clipboard.recordBelowLatest(
          ClipboardEntry(text: replacement, date: Date(), app: app, dictated: true))
        self.log("Replaced the dictation pasted in \(app)\(selected ? "" : " with ⌫")", "info")
      }
    }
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
