import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `nailgun daemon`: expands snippets as they are typed, records the clipboard, and runs the commands
/// written on stdin, one JSON object per line, e.g. `{"command":"pick"}`. Stdin is only read when the daemon runs in
/// a terminal or is started by another program, and the daemon exits when it closes. As `Nailgun.app` started by its
/// LaunchAgent with `daemon --standalone`, it never reads stdin.
final class Daemon {
  private let store: SnippetStore
  private let clipboard = ClipboardMonitor()
  private let selectionCopier = SelectionCopier()
  private var clipboardEnricher: ClipboardEnricher?
  /// Runs the periodic secrets scan of the clipboard history.
  private var clipboardScanTimer: Timer?
  /// Seconds between the scans of the clipboard history for secrets, the first one a minute after the start.
  private static let clipboardScanInterval: TimeInterval = 60 * 60
  private var secureInputTimer: Timer?
  private var secureInputWatch = SecureInput.Watch()
  /// How often Secure Input is checked, to tell who holds it and keeps snippets and hotkeys from working.
  private static let secureInputInterval: TimeInterval = 15
  /// Shown while `nailgun daemon rebuild` rebuilds the app, until it restarts this daemon or fails.
  private var rebuildAlert: Alert?
  private var buffer = TypingBuffer()
  private var monitor: KeyMonitor?
  private var lastCopyKey: Date?
  /// Icons of the image and files clips by path, read once.
  private var clipIcons: [String: NSImage] = [:]
  /// Ways to paste the clips previewed, by clip, computed once.
  private var clipOptions: [ClipboardEntry: [ClipOption]] = [:]
  /// Largest HTML of a rich text clip converted for its preview, in bytes, as it is converted on the main thread.
  private static let maxPreviewHTMLBytes = 256 * 1024
  private var menu: StatusMenu?
  private let automation = Automation()
  private var modules: [Module] = []
  /// The settings of the modules, nailgun.yaml's, read again by `reloadConfig`.
  private var settings: Settings?
  /// The node of the mesh, which sends a clip to the other machines' clipboards (`ClipKeyAction.sendToMachines`).
  private var meshService: MeshService?
  /// The mesh event setting the clipboard of every other machine to its text.
  private static let clipboardEvent = "clipboard.set"
  private var status = DaemonStatus()

  /// Name of the distributed notifications carrying commands from `nailgun daemon send` and `nailgun daemon action`, their object
  /// being the JSON command, e.g. `{"command":"action","name":"cheatsheet"}`.
  static let commandNotification = Notification.Name("dev.nailgun.command")

  /// Posts `command` to the running daemon, like `nailgun daemon send`.
  static func post(_ command: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: command) else {
      return
    }
    DistributedNotificationCenter.default().postNotificationName(
      commandNotification, object: String(decoding: data, as: UTF8.self), userInfo: nil, deliverImmediately: true)
  }

  /// Asks the running daemon to run the action `name` with `arguments`, like `nailgun daemon action`.
  static func postAction(_ name: String, arguments: [Any] = []) {
    post(["command": "action", "name": name, "args": arguments])
  }

  private let standalone: Bool
  private var commandObserver: NSObjectProtocol?

  init(configPath: String, standalone: Bool) {
    store = SnippetStore(configPath: configPath)
    self.standalone = standalone
  }

  /// Runs the daemon until stdin closes, or forever when `standalone`, e.g. started by its LaunchAgent.
  static func run(configPath: String, standalone: Bool) {
    // A write to the input of a command that exited, e.g. a `space` command answering prompts, fails instead.
    signal(SIGPIPE, SIG_IGN)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let daemon = Daemon(configPath: configPath, standalone: standalone)
    daemon.start()
    // Started as an app (`open`), the daemon would be App Napped in the background: its timers, commands and
    // subprocesses, e.g. a rebuild, slowed down.
    let activity = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Nailgun's daemon")
    withExtendedLifetime((daemon, activity)) {
      app.run()
    }
  }

  private func start() {
    status.startedAt = Date()
    store.onReload = { [weak self] in
      guard let self else {
        return
      }
      self.buffer.reset()
      self.clipboard.configure(self.store.config.clipboard)
      self.selectionCopier.configure(
        self.store.config.clipboard.autoCopySelection, exceptions: self.store.config.clipboard.exceptions)
      self.status.snippetCount = self.store.library.snippets.count
      self.status.errors = self.store.library.errors
      self.status.reloadedAt = Date()
      self.updateIcon()
    }
    selectionCopier.onCopyKey = { [weak self] in self?.clipboard.flagNextCopyAsSelection() }
    menu = StatusMenu(items: { [weak self] in self?.menuItems() ?? [] })
    Alert.show("Nailgun - Starting…")
    checkSecureInput()
    secureInputTimer = Timer.scheduledTimer(withTimeInterval: Self.secureInputInterval, repeats: true) {
      [weak self] _ in
      self?.checkSecureInput()
    }
    URLEvents.shared.start()
    // The rest runs once the app's run loop started, so the alert above shows before the loading.
    DispatchQueue.main.async { [weak self] in
      self?.load()
    }
  }

  /// Loads the snippets, hotkeys and modules, then says what was loaded and which permissions are missing.
  private func load() {
    let missing = missingPermissions()
    store.start()
    let monitor = KeyMonitor(
      onKey: { [weak self] key in self?.type(key) },
      onClick: { [weak self] in self?.buffer.reset() },
      onMouseDown: { [weak self] in self?.automation.exitMode() })
    if !monitor.start() {
      Output.log(
        "Could not monitor the keyboard, allow Nailgun in Privacy & Security → Accessibility", level: "error")
      if let holder = SecureInput.holder() {
        Alert.show("Nailgun could not monitor the keyboard: " + SecureInput.message(app: holder), seconds: 10)
      }
    }
    self.monitor = monitor
    registerActions()
    let moduleSettings = Settings()
    let context = ModuleContext(
      automation: automation, settings: moduleSettings, appEvents: AppEvents(), contexts: AppContexts(),
      clipboard: clipboard, mesh: MeshService(settings: moduleSettings),
      commands: { [weak self] in self?.commandItems() ?? [] })
    let settings = context.settings
    self.settings = settings
    meshService = context.mesh
    let clipboardInfo = MeshEventInfo(
      event: Self.clipboardEvent, summary: "Copies text to the clipboard, recorded in its history, and shows it.",
      arguments: [.init(name: "text", summary: "The text to copy")])
    context.mesh.handle(clipboardInfo) { arguments, from, _ in
      guard let text = arguments.first, Pasteboard.write(text, record: true) else {
        return
      }
      Alert.show("Clipboard from \(from): " + Picker.singleLine(text, limit: 100))
    }
    handleMeshActions(context.mesh)
    Alert.settings = settings.value("alerts", as: AlertSettings.self) ?? AlertSettings()
    settings.onChange {
      Alert.settings = settings.value("alerts", as: AlertSettings.self) ?? AlertSettings()
    }
    let enricher = ClipboardEnricher(contexts: context.contexts, monitor: clipboard) {
      settings.value("atlassian", as: AtlassianSettings.self).flatMap { $0.hasSite ? $0 : nil }
    }
    clipboard.onRecordText = { [weak self] entry in
      self?.flagSecret(entry)
      enricher.enrich(entry)
    }
    clipboard.onAlertAction = { [weak self] action, entry in
      self?.run(action, on: entry, copies: [entry])
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
      self?.scanClipboard(quiet: true)
    }
    clipboardScanTimer = Timer.scheduledTimer(withTimeInterval: Self.clipboardScanInterval, repeats: true) {
      [weak self] _ in
      self?.scanClipboard(quiet: true)
    }
    clipboardEnricher = enricher
    modules = Modules.all.map { $0.init(context: context) }
    for module in modules {
      module.start()
    }
    automation.start()
    if !standalone {
      readCommands()
    }
    commandObserver = DistributedNotificationCenter.default().addObserver(
      forName: Self.commandNotification, object: nil, queue: .main
    ) { [weak self] notification in
      if let json = notification.object as? String {
        self?.run(Data(json.utf8))
      }
    }
    Output.send("ready", ["pid": ProcessInfo.processInfo.processIdentifier])
    let loaded = "Nailgun - Loaded \(status.snippetCount) snippets and \(automation.hotkeyCount) hotkeys"
    if let first = missing.first {
      Alert.show(
        loaded + "\nAllow " + missing.map(\.name).joined(separator: " and ") + " in Privacy & Security", seconds: 8)
      if let url = URL(string: first.settingsURL) {
        NSWorkspace.shared.open(url)
      }
    } else {
      Alert.show(loaded)
    }
  }

  /// Returns the permissions this build lacks, logging each and asking macOS to list it in Privacy & Security, since a
  /// grant made to an earlier signature does not carry over and window control or snippet expansion then silently do
  /// nothing.
  private func missingPermissions() -> [(name: String, settingsURL: String)] {
    var missing: [(name: String, settingsURL: String)] = []
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    if !AXIsProcessTrustedWithOptions(options) {
      Output.log(
        "Accessibility is not granted, so windows cannot be moved: allow Nailgun in Privacy & Security → Accessibility",
        level: "error")
      missing.append(("Accessibility", "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"))
    }
    // Without Input Monitoring the key monitor starts but receives no keys, so snippets never expand.
    if !CGPreflightListenEventAccess() {
      _ = CGRequestListenEventAccess()
      Output.log(
        "Input Monitoring is not granted, so snippets do not expand: allow Nailgun in Privacy & Security → Input Monitoring",
        level: "error")
      missing.append(
        ("Input Monitoring", "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"))
    }
    return missing
  }

  // MARK: Commands

  private func readCommands() {
    var pending = Data()
    FileHandle.standardInput.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      if data.isEmpty {
        handle.readabilityHandler = nil
        DispatchQueue.main.async {
          exit(0)
        }
        return
      }
      pending.append(data)
      while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
        let line = pending.subdata(in: pending.startIndex..<newline)
        pending.removeSubrange(pending.startIndex...newline)
        DispatchQueue.main.async {
          self?.run(line)
        }
      }
    }
  }

  private func run(_ line: Data) {
    guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
      let command = object["command"] as? String
    else {
      Output.log("Invalid command: \(String(decoding: line, as: UTF8.self))", level: "error")
      return
    }
    switch command {
    case "pick":
      showSnippetTabs()
    case "pickEmoji":
      let name = store.config.emojiGroup
      showSnippets(SnippetMatcher.inGroup(store.library.snippets, name: name), placeholder: name, withoutGroup: true)
    case "clipboard":
      pickClipboard()
    case "add":
      add(text: object["text"] as? String ?? "", source: object["source"] as? String ?? "selection")
    case "reload":
      reloadConfig()
    case "logs":
      showLogs()
    case "action":
      let arguments = (object["args"] as? [Any] ?? []).map { value -> ActionArgument in
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
          return .number(number.doubleValue)
        }
        if let bool = value as? Bool {
          return .bool(bool)
        }
        return .string("\(value)")
      }
      automation.run(action: object["name"] as? String ?? "", arguments: arguments)
    default:
      Output.log("Unknown command: \(command)", level: "error")
    }
  }

  // MARK: Expansion

  private func type(_ key: KeyMonitor.Key) {
    noticeDoubleCopy(key)
    automation.noticeKey(key)
    if status.expansionPaused {
      return
    }
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    let vim = app.map { store.config.vimApps.contains($0) } ?? false
    guard
      let match = buffer.type(
        keyCode: key.keyCode, characters: key.characters, hasModifiers: key.hasModifiers, library: store.library,
        vim: vim)
    else {
      return
    }
    if match.snippets.count == 1 {
      expand(match.snippets[0], trigger: match.trigger)
    } else {
      pickDuplicate(match.snippets, trigger: match.trigger)
    }
  }

  /// Shows a menu at the text cursor, else at the mouse, listing the snippets of a duplicate trigger, and expands the
  /// one picked. Closing it keeps the typed trigger. Out of the key event tap, which a menu would hold up.
  private func pickDuplicate(_ snippets: [Snippet], trigger: String) {
    Caret.point { [weak self] point in
      let menu = SnippetMenu(snippets: snippets) { snippet in
        // The app needs a moment to take the keyboard back from the menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
          self?.expand(snippet, trigger: trigger)
        }
      }
      menu.popUp(at: point ?? NSEvent.mouseLocation)
    }
  }

  /// Deletes the typed trigger and inserts the snippet text, once its prompts are answered.
  /// The trigger is kept when a prompt is cancelled.
  private func expand(_ snippet: Snippet, trigger: String) {
    let hasPrompts = !(snippet.prompts ?? []).isEmpty
    resolve(snippet) { [weak self] text in
      guard let self else {
        return
      }
      // After a prompt, the app needs a moment to take the keyboard back.
      DispatchQueue.main.asyncAfter(deadline: .now() + (hasPrompts ? 0.15 : 0)) {
        KeyPoster.press(KeyPoster.delete, count: trigger.count)
        self.insert(text + SnippetMatcher.appendFor(snippet, trigger: trigger))
        self.playSound()
        Alert.show(SnippetMatcher.expandedAlert(snippet, trigger: trigger))
        Output.log(SnippetMatcher.expandedLog(snippet, trigger: trigger), logger: "snippets")
      }
    }
  }

  /// Returns the placeholder values of a snippet rendered now, with the latest text clips of the clipboard history and
  /// the Markdown link of the clipboard when a copy of it in the history knows what it is, else of the page it was copied
  /// from, quoting it.
  private func snippetValues() -> SnippetValues {
    let text = Pasteboard.text()
    return .current(
      clipboard: text, clips: clipboard.history.recentTexts(limit: Self.maxClipPlaceholders),
      clipboardLink: ClipMarkdown.linkOrQuote(forText: text, in: clipboard.history.entries),
      richText: NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(store.config.richTextApps.contains)
        ?? false)
  }

  /// Highest `N` of the `{clipboard:N}` placeholders.
  private static let maxClipPlaceholders = 20

  private func insert(_ text: String) {
    let rendered = SnippetMatcher.render(text, values: snippetValues())
    Pasteboard.paste(rendered, pasteDelay: store.config.pasteDelay, restoreDelay: store.config.restoreDelay)
  }

  private func playSound() {
    guard let name = store.config.sound else {
      return
    }
    guard let sound = NSSound(named: NSSound.Name(name)) else {
      Output.log("Unknown snippet sound: \(name)", level: "warning")
      return
    }
    sound.play()
  }

  // MARK: Prompts

  /// Calls `onText` with the text of `snippet`, after asking its prompts in order. Nothing is called when one is
  /// cancelled.
  private func resolve(_ snippet: Snippet, onText: @escaping (String) -> Void) {
    let prompts = snippet.prompts ?? []
    var values: [String: String] = [:]
    func ask(_ index: Int) {
      guard index < prompts.count else {
        onText(SnippetPrompts.text(of: snippet, values: values))
        return
      }
      let prompt = prompts[index]
      var shown: [SnippetChoice] = []
      Picker.shared.show(
        PickerRequest(
          placeholder: SnippetPrompts.placeholder(prompt, index: index + 1, count: prompts.count),
          rows: { query in
            shown = SnippetPrompts.rows(prompt, query: query)
            return shown.enumerated().map { PickerRow(text: $1.text, subText: $1.subText, id: $0) }
          },
          onChoose: { row, _ in
            guard let row else {
              return
            }
            values[prompt.name] = SnippetPrompts.answer(shown[row.id], values: values)
            ask(index + 1)
          }))
    }
    ask(0)
  }

  // MARK: Pickers

  private func showSnippets(_ snippets: [Snippet], placeholder: String, withoutGroup: Bool) {
    let config = store.config
    Picker.shared.show(
      PickerRequest(
        placeholder: placeholder,
        rows: { query in
          SnippetMatcher.matchingTiers(snippets, query: query).flatMap { $0 }.map { index in
            Self.snippetRow(snippets[index], id: index, withoutGroup: withoutGroup, config: config)
          }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.paste(snippets[row.id])
          }
        },
        onCopy: { [weak self] row in self?.copy(snippets[row.id]) },
        onDelete: { [weak self] row in self?.confirmDelete(snippets[row.id]) },
        preview: { row in Self.snippetPreview(snippets[row.id]) },
        details: { row in Self.snippetDetails(snippets[row.id], config: config) },
        keyActions: snippetKeyActions { snippets[$0.id] },
        shortcuts: { row in
          PickerShortcuts.text(
            row: row.map { Self.snippetShortcuts(snippets[$0.id], config: config) } ?? [],
            picker: Self.snippetPickerShortcuts)
        }))
  }

  /// Shortcuts of the snippet and clipboard pickers acting on any row.
  private static let pickerShortcuts = ["⏎ pastes", "⌘C copies", "⌘1–9 pastes that row", "esc closes"]

  /// Shortcuts of the pickers listing snippets, fn⌫ deleting a clip, or a snippet after a confirmation.
  private static let snippetPickerShortcuts = pickerShortcuts + ["fn⌫ deletes"]

  /// Returns the picker row of a snippet: its label, then whether it is public or private, its triggers and its text.
  private static func snippetRow(_ snippet: Snippet, id: Int, withoutGroup: Bool, config: SnippetsConfig) -> PickerRow {
    let triggers = (snippet.shown ?? snippet.triggers).joined(separator: " ")
    return PickerRow(
      text: SnippetMatcher.label(snippet, withoutGroup: withoutGroup),
      subText: snippetVisibility(snippet, config: config) + triggers + "  " + SnippetMatcher.preview(snippet), id: id)
  }

  /// Returns whether `snippet` is public or private, e.g. `Private · `, empty for a generated snippet.
  private static func snippetVisibility(_ snippet: Snippet, config: SnippetsConfig) -> String {
    return SnippetMover.visibility(of: snippet, config: config).label.map { $0 + " · " } ?? ""
  }

  /// Returns the hints of the shortcuts of `snippet`: ⌘O opening its file, ⌘P moving it between the public and
  /// private snippets, e.g. `⌘P makes public`, unless it cannot move, e.g. a generated snippet.
  private static func snippetShortcuts(_ snippet: Snippet, config: SnippetsConfig) -> [String] {
    var hints = snippet.source == nil ? [] : ["⌘O opens its file"]
    if SnippetMover.destination(of: snippet, config: config) != nil {
      hints.append(
        "⌘P makes " + (SnippetMover.visibility(of: snippet, config: config) == .private ? "public" : "private"))
    }
    return hints
  }

  /// Returns the preview of `snippet`: its text.
  private static func snippetPreview(_ snippet: Snippet) -> PickerPreview? {
    return snippet.text.isEmpty ? nil : .text(snippet.text)
  }

  /// Returns the details of `snippet`: whether it is public or private, and its file.
  private static func snippetDetails(_ snippet: Snippet, config: SnippetsConfig) -> [PickerPreview] {
    guard let source = snippet.source else {
      return []
    }
    let visibility = SnippetMover.visibility(of: snippet, config: config).label ?? "Generated"
    return [.text(visibility + " snippet\n" + (source as NSString).abbreviatingWithTildeInPath, title: "Snippet")]
  }

  /// Opens the file of `snippet` with `nailgun open`, at its line in a group file.
  private static func openSnippetFile(_ snippet: Snippet) {
    guard let source = snippet.source, let binary = Bundle.main.executablePath else {
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      var arguments = ["open", source]
      if let index = snippet.sourceIndex, let contents = try? String(contentsOfFile: source, encoding: .utf8),
        let line = SnippetLocator.line(ofSnippetAt: index, in: contents)
      {
        arguments.append(String(line))
      }
      ProcessRunner.start(binary, arguments) { result in
        if !result.succeeded {
          Output.log("Could not open \(source): \(result.stdout) \(result.stderr)", level: "warning")
        }
      }
    }
  }

  /// The picker shortcuts of snippets, `snippet` returning the snippet of a row, nil for another row: ⌘O opens its
  /// file, ⌘P moves it between the public and private snippets.
  private func snippetKeyActions(_ snippet: @escaping (PickerRow) -> Snippet?) -> [PickerKeyAction] {
    let config = store.config
    let destination = { (row: PickerRow) in snippet(row).flatMap { SnippetMover.destination(of: $0, config: config) } }
    return [
      PickerKeyAction(
        key: "o", modifiers: .command, applies: { snippet($0)?.source != nil },
        run: { row in
          if let snippet = snippet(row) {
            Self.openSnippetFile(snippet)
          }
        }),
      PickerKeyAction(
        key: "p", modifiers: .command, applies: { destination($0) != nil },
        run: { [weak self] row in
          guard let snippet = snippet(row), let file = destination(row) else {
            return
          }
          self?.move(snippet, to: file)
        }),
    ]
  }

  /// Asks to delete `snippet` in a picker of its own, ⏎ deleting it and reloading the snippets, esc keeping it. Shown
  /// once the picker it was asked from has read its rows again.
  private func confirmDelete(_ snippet: Snippet) {
    let file = (snippet.source as NSString?)?.abbreviatingWithTildeInPath ?? "no file"
    let row = PickerRow(
      text: "🗑 Delete \(SnippetMatcher.label(snippet))?",
      subText: (snippet.shown ?? snippet.triggers).joined(separator: " ") + " · " + file, id: 0)
    DispatchQueue.main.async {
      Picker.shared.show(
        PickerRequest(
          placeholder: "⏎ deletes the snippet, esc keeps it", rows: { _ in [row] },
          onChoose: { [weak self] chosen, _ in
            if chosen != nil {
              self?.delete(snippet)
            }
          }))
    }
  }

  /// Deletes `snippet`, see `SnippetMover.delete`, and reloads the snippets.
  private func delete(_ snippet: Snippet) {
    do {
      try SnippetMover.delete(snippet)
      store.reload()
      Output.alert("Snippets - Deleted " + SnippetMatcher.label(snippet))
    } catch {
      Output.log("Could not delete the snippet: \(error)", level: "error", logger: "snippets")
      Output.alert("Snippets - Could not delete: \(error)")
    }
  }

  /// Moves `snippet` to `file`, see `SnippetMover.move`, and reloads the snippets.
  private func move(_ snippet: Snippet, to file: String) {
    do {
      try SnippetMover.move(snippet, to: file)
      store.reload()
      Output.alert("Snippets - Moved to " + (file as NSString).abbreviatingWithTildeInPath)
    } catch {
      Output.log("Could not move the snippet to \(file): \(error)", level: "error", logger: "snippets")
      Output.alert("Snippets - Could not move: \(error)")
    }
  }

  /// Pastes `snippet`, once its prompts are answered.
  private func paste(_ snippet: Snippet) {
    resolve(snippet) { [weak self] text in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        self?.insert(text)
      }
    }
  }

  /// Copies `snippet` with its placeholders replaced, once its prompts are answered.
  private func copy(_ snippet: Snippet) {
    resolve(snippet) { [weak self] text in
      guard let self else {
        return
      }
      let rendered = SnippetMatcher.render(text, values: self.snippetValues())
      let copied = rendered.text + rendered.trailing
      Pasteboard.write(copied, record: true)
      Output.alert("Copied: " + Picker.singleLine(copied, limit: 100))
    }
  }

  /// Shows every snippet, with a tab per group above them, `All` first.
  /// Name of the snippet picker's tab listing the clipboard history, whose clips also follow the snippets in `All`.
  private static let clipboardTab = "Clipboard"

  private static let snippetPickerPlaceholder = "Snippets and clipboard"
  private static let clipboardPickerPlaceholder = "Clipboard, then snippets"

  /// The query typed in the picker shown when it is the one with `placeholder`, else "": switching between the snippet
  /// and the clipboard pickers keeps what was typed.
  private static func queryKept(from placeholder: String) -> String {
    return Picker.shared.shownPlaceholder == placeholder ? Picker.shared.shownQuery ?? "" : ""
  }

  /// Shows every snippet then the clipboard history, with a tab per group above them, `All` then `Clipboard` first,
  /// with the query typed in the clipboard picker when it shows.
  /// Clip rows have negative ids, `-1` being the first clip.
  private func showSnippetTabs() {
    let mesh = meshHasHosts()
    let all = store.library.snippets
    var tabs = SnippetMatcher.tabs(all)
    tabs.insert(Self.clipboardTab, at: 1)
    var tab = SnippetMatcher.allTab
    var snippets = all
    let clips = clipboard.history.entries
    let formatter = Self.clipDateFormatter()
    let config = store.config
    let copiesByKey = ClipKeyAction.copies(in: clips)
    func clip(_ row: PickerRow) -> ClipboardEntry? {
      return row.id < 0 ? clips[-row.id - 1] : nil
    }
    func copies(_ entry: ClipboardEntry) -> [ClipboardEntry] {
      return entry.groupKey.flatMap { copiesByKey[$0] } ?? [entry]
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: Self.snippetPickerPlaceholder,
        query: Self.queryKept(from: Self.clipboardPickerPlaceholder),
        search: { [weak self] query in
          let searched = tab
          let listed = tab == Self.clipboardTab ? [] : SnippetMatcher.inTab(all, tab: tab)
          return PickerSearch(
            rows: {
              let snippetRows = SnippetMatcher.matchingTiers(listed, query: query).map { tier in
                tier.map { index in
                  Self.snippetRow(
                    listed[index], id: index, withoutGroup: searched != SnippetMatcher.allTab, config: config)
                }
              }
              guard searched == SnippetMatcher.allTab || searched == Self.clipboardTab else {
                return snippetRows.flatMap { $0 }
              }
              let clipRows = FuzzyMatcher.exactTiers(
                Array(clips.indices), query: query, text: { clips[$0].searchText }, own: { clips[$0].text }
              ).map { tier in
                tier.map { index in
                  let entry = clips[index]
                  return Self.clipRow(
                    entry, id: -index - 1, formatter: formatter,
                    group: searched == SnippetMatcher.allTab ? Self.clipboardTab : nil, copies: copies(entry).count)
                }
              }
              return FuzzyMatcher.interleave(snippetRows, clipRows)
            },
            finish: { rows in
              snippets = listed
              return self?.withClipIcons(rows, clip: clip) ?? rows
            })
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          if let entry = clip(row) {
            self?.pasteClip(entry)
          } else {
            self?.paste(snippets[row.id])
          }
        },
        onCopy: { [weak self] row in
          if let entry = clip(row) {
            self?.copyClip(entry)
          } else {
            self?.copy(snippets[row.id])
          }
        },
        onModifiedChoose: { [weak self] row, modifiers in
          if let entry = clip(row) {
            self?.chooseClip(entry, modifiers: modifiers, copies: copies(entry))
          } else {
            self?.paste(snippets[row.id])
          }
        },
        onDelete: { [weak self] row in
          if let entry = clip(row) {
            self?.clipboard.remove(entry)
          } else {
            self?.confirmDelete(snippets[row.id])
          }
        },
        preview: { [weak self] row in
          clip(row).flatMap { self?.clipPreview($0) } ?? (row.id >= 0 ? Self.snippetPreview(snippets[row.id]) : nil)
        },
        details: { [weak self] row in
          clip(row).map { self?.clipDetails($0) ?? [] }
            ?? (row.id >= 0 ? Self.snippetDetails(snippets[row.id], config: config) : [])
        },
        tabs: tabs,
        onTab: { index in tab = tabs[index] },
        keyActions: clipKeyActions(clip, copies: copies) + snippetKeyActions { $0.id >= 0 ? snippets[$0.id] : nil },
        shortcuts: { row in
          let entry = row.flatMap(clip)
          let snippet = row.flatMap { $0.id >= 0 ? snippets[$0.id] : nil }
          return PickerShortcuts.text(
            row: entry.map { ClipKeyAction.hints(for: $0, copies: copies($0).count, mesh: mesh) }
              ?? snippet.map { Self.snippetShortcuts($0, config: config) } ?? [],
            picker: Self.snippetPickerShortcuts + PickerShortcuts.tabs)
        },
        header: { row in clip(row).flatMap(Self.clipHeader) }))
  }

  /// Seconds between the two ⌘C of a double ⌘C merging copies.
  private static let doubleCopySeconds: TimeInterval = 0.5
  private static let cKeyCode: Int64 = 8

  /// Asks the clipboard history to merge the next copy into the previous one on a double ⌘C, like Alfred's ⌘CC.
  private func noticeDoubleCopy(_ key: KeyMonitor.Key) {
    guard key.keyCode == Self.cKeyCode, key.commandOnly else {
      return
    }
    let now = Date()
    if let last = lastCopyKey, now.timeIntervalSince(last) < Self.doubleCopySeconds {
      lastCopyKey = nil
      Output.log("Double ⌘C, merging the next copy", level: "debug", logger: "clipboard")
      clipboard.mergeNextCopy()
    } else {
      lastCopyKey = now
    }
  }

  /// Shows the clipboard history, with a tab per kind; in `All`, the snippets matching a typed query follow the clips;
  /// it starts with the query typed in the snippet picker when it shows.
  /// Snippet rows have negative ids, `-1` being the first snippet.
  private func pickClipboard() {
    let mesh = meshHasHosts()
    clipboardEnricher?.annotateConfluencePages()
    var entries = clipboard.history.entries
    var kind: ClipboardKind?
    let snippets = store.library.snippets
    let formatter = Self.clipDateFormatter()
    let config = store.config
    func clip(_ row: PickerRow) -> ClipboardEntry? {
      return row.id >= 0 ? entries[row.id] : nil
    }
    func snippet(_ row: PickerRow) -> Snippet? {
      return row.id < 0 ? snippets[-row.id - 1] : nil
    }
    // The copies of each item in the whole history, whichever tab lists it.
    var copiesByKey: [String: [ClipboardEntry]] = [:]
    func copies(_ entry: ClipboardEntry) -> [ClipboardEntry] {
      return entry.groupKey.flatMap { copiesByKey[$0] } ?? [entry]
    }
    func choose(_ row: PickerRow) {
      if let entry = clip(row) {
        pasteClip(entry)
      } else if let snippet = snippet(row) {
        paste(snippet)
      }
    }
    let request =
      PickerRequest(
        placeholder: Self.clipboardPickerPlaceholder,
        query: Self.queryKept(from: Self.snippetPickerPlaceholder),
        search: { [weak self] query in
          let history = self?.clipboard.history.entries ?? entries
          let searched = kind
          var found: [ClipboardEntry] = []
          var foundCopies: [String: [ClipboardEntry]] = [:]
          return PickerSearch(
            rows: {
              foundCopies = ClipKeyAction.copies(in: history)
              found = history.filter { $0.isListed(in: searched) }
              var listed = Array(found.indices)
              if searched?.isGrouped == true {
                listed = ClipboardKind.groups(found).map { $0[0] }
              }
              let clipRows = FuzzyMatcher.exactTiers(
                listed, query: query, text: { found[$0].searchText }, own: { found[$0].text }
              ).map { tier in
                tier.map { index in
                  let entry = found[index]
                  let count = entry.groupKey.flatMap { foundCopies[$0]?.count } ?? 1
                  return Self.clipRow(entry, id: index, formatter: formatter, copies: count)
                }
              }
              guard searched == nil, !query.trimmingCharacters(in: .whitespaces).isEmpty else {
                return clipRows.flatMap { $0 }
              }
              let snippetRows = SnippetMatcher.matchingTiers(snippets, query: query).map { tier in
                tier.map { Self.snippetRow(snippets[$0], id: -$0 - 1, withoutGroup: false, config: config) }
              }
              return FuzzyMatcher.interleave(clipRows, snippetRows)
            },
            finish: { rows in
              entries = found
              copiesByKey = foundCopies
              return self?.withClipIcons(rows, clip: clip) ?? rows
            })
        },
        onChoose: { row, _ in
          if let row {
            choose(row)
          }
        },
        onCopy: { [weak self] row in
          if let entry = clip(row) {
            self?.copyClip(entry)
          } else if let snippet = snippet(row) {
            self?.copy(snippet)
          }
        },
        onModifiedChoose: { [weak self] row, modifiers in
          if let entry = clip(row) {
            self?.chooseClip(entry, modifiers: modifiers, copies: copies(entry))
          } else {
            choose(row)
          }
        },
        onDelete: { [weak self] row in
          if let entry = clip(row) {
            self?.clipboard.remove(entry)
          } else if let snippet = snippet(row) {
            self?.confirmDelete(snippet)
          }
        },
        preview: { [weak self] row in
          clip(row).flatMap { self?.clipPreview($0) } ?? snippet(row).flatMap(Self.snippetPreview)
        },
        details: { [weak self] row in
          clip(row).map { self?.clipDetails($0) ?? [] }
            ?? snippet(row).map { Self.snippetDetails($0, config: config) } ?? []
        },
        tabs: ClipboardKind.tabs,
        onTab: { index in kind = ClipboardKind.ofTab(index) },
        keyActions: clipKeyActions(clip, copies: copies) + snippetKeyActions(snippet),
        shortcuts: { row in
          let clipped = row.flatMap(clip)
          let snippetShortcuts = row.flatMap(snippet).map { Self.snippetShortcuts($0, config: config) }
          return PickerShortcuts.text(
            row: clipped.map { ClipKeyAction.hints(for: $0, copies: copies($0).count, mesh: mesh) }
              ?? snippetShortcuts ?? [],
            picker: Self.snippetPickerShortcuts + PickerShortcuts.tabs)
        },
        header: { row in clip(row).flatMap(Self.clipHeader) })
    Picker.shared.show(request)
    refreshPullRequests(of: request)
  }

  /// Shows the `copies` of the same item, e.g. a pull request's pages, latest first, ⏎ pasting the one picked.
  private func pickCopies(_ copies: [ClipboardEntry], formatter: RelativeDateTimeFormatter) {
    let mesh = meshHasHosts()
    var copies = copies
    func clip(_ row: PickerRow) -> ClipboardEntry? {
      return copies.indices.contains(row.id) ? copies[row.id] : nil
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Copies of " + (copies.first.map(Self.clipTitle) ?? ""),
        search: { [weak self] query in
          let searched = copies
          return PickerSearch(
            rows: {
              FuzzyMatcher.exactFirst(Array(searched.indices), query: query) { searched[$0].text }.map { index in
                let entry = searched[index]
                return PickerRow(text: entry.text, subText: Self.clipMetadata(entry, formatter: formatter), id: index)
              }
            },
            finish: { rows in
              copies = searched
              return self?.withClipIcons(rows, clip: clip) ?? rows
            })
        },
        onChoose: { [weak self] row, _ in
          if let entry = row.flatMap(clip) {
            self?.pasteClip(entry)
          }
        },
        onCopy: { [weak self] row in
          if let entry = clip(row) {
            self?.copyClip(entry)
          }
        },
        onDelete: { [weak self] row in
          if let entry = clip(row) {
            self?.clipboard.remove(entry)
            copies.remove(at: row.id)
          }
        },
        preview: { [weak self] row in clip(row).flatMap { self?.clipPreview($0) } },
        details: { [weak self] row in clip(row).map { self?.clipDetails($0) ?? [] } ?? [] },
        keyActions: clipKeyActions(clip) { [$0] },
        shortcuts: { row in
          PickerShortcuts.text(
            row: row.flatMap(clip).map { ClipKeyAction.hints(for: $0, mesh: mesh) } ?? [],
            picker: Self.snippetPickerShortcuts)
        }))
  }

  /// Refreshes the pull request clips not looked up lately while the clipboard picker of `request` shows their cached
  /// details, saying so above the rows, then shows the new details.
  private func refreshPullRequests(of request: PickerRequest) {
    let count =
      clipboardEnricher?.refreshPullRequests(of: clipboard.history.entries) {
        Picker.shared.refresh(id: request.id, message: nil)
      } ?? 0
    if count > 0 {
      Picker.shared.refresh(
        id: request.id, message: "Refreshing \(count) pull request\(count == 1 ? "" : "s") from GitHub…")
    }
  }

  /// The picker shortcuts of clips, see `ClipKeyAction`, `clip` returning the clip of a row, nil for another row, and
  /// `copies` the copies of the item of a clip. ⌘⏎ is the picker's `onModifiedChoose`, see `chooseClip`.
  private func clipKeyActions(
    _ clip: @escaping (PickerRow) -> ClipboardEntry?, copies: @escaping (ClipboardEntry) -> [ClipboardEntry]
  ) -> [PickerKeyAction] {
    let mesh = meshHasHosts()
    return ClipKeyAction.allCases.filter { $0 != .pickCopies }.map { action in
      PickerKeyAction(
        key: action.key, modifiers: action.shift ? [.command, .shift] : .command,
        applies: { row in clip(row).map { action.applies(to: $0, copies: copies($0).count, mesh: mesh) } ?? false },
        run: { [weak self] row in
          if let entry = clip(row) {
            self?.run(action, on: entry, copies: copies(entry))
          }
        })
    }
  }

  /// Pastes the clip `entry` chosen with ⏎ and `modifiers`, ⌘⏎ picking one of its `copies` when it has several.
  private func chooseClip(_ entry: ClipboardEntry, modifiers: NSEvent.ModifierFlags, copies: [ClipboardEntry]) {
    if modifiers.contains(.command), ClipKeyAction.pickCopies.applies(to: entry, copies: copies.count) {
      run(.pickCopies, on: entry, copies: copies)
    } else {
      pasteClip(entry)
    }
  }

  /// Runs the key `action` on the clip `entry`, one of the `copies` of its item.
  private func run(_ action: ClipKeyAction, on entry: ClipboardEntry, copies: [ClipboardEntry]) {
    switch action {
    case .pickCopies:
      DispatchQueue.main.async { [weak self] in self?.pickCopies(copies, formatter: Self.clipDateFormatter()) }
    case .space: Self.pickSpaceAction(entry)
    case .intake: Self.startIntake(entry)
    case .pasteAs: Self.pickPasteAction(entry)
    case .link: ClipMarkdown.link(entry).map(Self.pasteText)
    case .open:
      if let page = entry.webURL.flatMap(URL.init(string:)) {
        NSWorkspace.shared.open(page)
      } else {
        Self.openClip(entry)
      }
    case .markup: Self.annotateClip(entry)
    case .remind: Self.addReminder(entry)
    case .copyPaths:
      let paths = entry.paths.joined(separator: "\n")
      Pasteboard.write(paths, record: true)
      Alert.show("Copied: " + Picker.singleLine(paths, limit: 100))
    case .save:
      if !alertIfRedacted(entry) {
        add(text: entry.text, source: "clipboard")
      }
    case .deleteSecrets: deleteSecrets()
    case .sendToMachines:
      meshService?.send(Self.clipboardEvent, arguments: [entry.text])
      Alert.show("Sent to every machine's clipboard: " + Picker.singleLine(entry.text, limit: 100))
    case .prompt: Daemon.postAction("herdr.promptWith", arguments: [entry.text])
    }
  }

  /// Shows a picker of `actions` for the clip, each row its title, the `preview` of the highlighted action (by its
  /// index) beside it, running the one picked; shown once the picker it was asked from has closed.
  private static func pickClipAction<Action>(
    _ entry: ClipboardEntry, placeholder: String, actions: [Action], title: (Action) -> String,
    preview: ((Int) -> PickerPreview?)? = nil, run: @escaping (Action) -> Void
  ) {
    let subText =
      Picker.singleLine(clipTitle(entry), limit: 80) + " · " + clipMetadata(entry, formatter: clipDateFormatter())
    let rows = actions.enumerated().map { PickerRow(text: title($0.element), subText: subText, id: $0.offset) }
    DispatchQueue.main.async {
      Picker.shared.show(
        PickerRequest(
          placeholder: placeholder, rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
          onChoose: { chosen, _ in
            if let chosen {
              run(actions[chosen.id])
            }
          }, preview: preview.map { preview in { row in preview(row.id) } }))
    }
  }

  /// Opens the reminder prompt (`reminders.add`) on the clip: its text, or the title of the page a link points to,
  /// the page it was copied from kept in the reminder's notes.
  private static func addReminder(_ entry: ClipboardEntry) {
    if let image = entry.image {
      Daemon.postAction("reminders.addImage", arguments: [image])
      return
    }
    let title = clipTitle(entry)
    let link = entry.webURL ?? entry.source?.url ?? ""
    let text = entry.isURL && title != entry.text ? title : entry.text
    Daemon.postAction("reminders.add", arguments: [text, entry.source?.title ?? title, link])
  }

  /// Starts work from the clip (`space intake`): its pull request, else its text, a link included.
  private static func startIntake(_ entry: ClipboardEntry) {
    Daemon.postAction(
      "spaces.run",
      arguments: [
        "create", "intake", "--", entry.pullRequestURL ?? entry.text.trimmingCharacters(in: .whitespacesAndNewlines),
      ])
  }

  /// Asks what to do with the clip in the spaces, see `ClipSpaceAction`, then does it through `spaces.run`.
  private static func pickSpaceAction(_ entry: ClipboardEntry) {
    let space = { (arguments: [String]) in Daemon.postAction("spaces.run", arguments: arguments) }
    let pullRequest = entry.pullRequestURL
    pickClipAction(
      entry, placeholder: "Space: what to do with it", actions: ClipSpaceAction.applying(to: entry), title: \.title
    ) { action in
      switch action {
      case .createSpace:
        if let issue = entry.jiraIssue {
          space(["create", issue.key, "--pick-child"])
        } else {
          pullRequest.map { space(["create", $0]) }
        }
      case .addTask: entry.jiraIssue.map { space(["tasks", "add", $0.key, "--pick-child"]) }
      case .addPullRequest: pullRequest.map { space(["prs", "add", $0]) }
      case .review: pullRequest.map { space(["create", "review", $0]) }
      case .checkOut: pullRequest.map { space(["prs", "checkout", $0]) }
      case .addContext: entry.webURL.map { space(["contexts", "add", $0]) }
      case .intake: startIntake(entry)
      case .promptAgent:
        if let image = entry.image {
          Daemon.postAction("herdr.promptWithImage", arguments: [image])
        } else {
          Daemon.postAction("herdr.promptWith", arguments: [entry.text])
        }
      case .scratch: space(["create", "scratch", "--", entry.text])
      }
    }
  }

  /// Asks how to paste the clip, see `ClipPasteAction`, the output of the highlighted way beside the picker, then
  /// pastes it so; the outputs are computed first, in the background.
  private static func pickPasteAction(_ entry: ClipboardEntry) {
    let actions = ClipPasteAction.applying(to: entry)
    let htmlFile = entry.html
    DispatchQueue.global(qos: .userInitiated).async {
      let html = htmlFile.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
      let outputs = actions.map { $0.output(for: entry, html: html) }
      DispatchQueue.main.async {
        pickClipAction(
          entry, placeholder: "Paste as", actions: actions, title: { $0.title(for: entry) },
          preview: { index in .text(outputs[index] ?? "Nothing to paste", title: "Pastes") },
          run: { action in
            guard let index = actions.firstIndex(of: action), let output = outputs[index] else {
              Alert.show("Clipboard - Nothing to paste as \(action.title(for: entry))")
              return
            }
            if let html = action.html(output) {
              pasteRichText(html: html, text: output)
            } else {
              pasteText(output)
            }
          })
      }
    }
  }

  /// Opens an image clip in Preview, the files of a files clip with their default app.
  /// Opens the image `entry` in Preview, then shows its markup toolbar (View › Show Markup Toolbar, ⇧⌘A) once Preview is
  /// in front.
  private static func annotateClip(_ entry: ClipboardEntry) {
    openClip(entry)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
      guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Preview" else {
        Alert.show("Preview is not in front: show its markup toolbar with ⇧⌘A")
        return
      }
      KeyPoster.press(0, flags: [.maskShift, .maskCommand])
    }
  }

  private static func openClip(_ entry: ClipboardEntry) {
    let urls = entry.paths.map { URL(fileURLWithPath: $0) }
    guard entry.image != nil,
      let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview")
    else {
      for url in urls {
        NSWorkspace.shared.open(url)
      }
      return
    }
    NSWorkspace.shared.open(urls, withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration()) {
      _, error in
      if let error {
        DispatchQueue.main.async { Alert.show("Could not open the image: \(error.localizedDescription)") }
      }
    }
  }

  private static func clipDateFormatter() -> RelativeDateTimeFormatter {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return formatter
  }

  /// Returns the picker row of a clip: its `clipTitle`, after `ClipboardKind.automaticSymbol` when nailgun added it,
  /// prefixed `<group> - ` like a snippet of a group when `group`
  /// is set, then its `clipMetadata`, its shortcuts being in the picker's shortcuts overlay.
  private static func clipRow(
    _ entry: ClipboardEntry, id: Int, formatter: RelativeDateTimeFormatter, group: String? = nil, copies: Int = 1
  ) -> PickerRow {
    let title = clipTitle(entry)
    let shown = entry.isAutomatic ? ClipboardKind.automaticSymbol + " " + title : title
    let text = group.map { $0 + " - " + shown } ?? shown
    return PickerRow(text: text, subText: clipMetadata(entry, formatter: formatter, copies: copies), id: id)
  }

  /// Returns `rows` with the icon of the clip of each, see `clip`, on the main thread, which keeps the icon cache.
  private func withClipIcons(_ rows: [PickerRow], clip: (PickerRow) -> ClipboardEntry?) -> [PickerRow] {
    return rows.map { row in
      var row = row
      row.icon = clip(row).flatMap(clipIcon)
      return row
    }
  }

  /// Returns what the picker rows of a clip show as its text: the title of its comment, pull request, commit, Jira
  /// issue or Confluence page, else its text.
  private static func clipTitle(_ entry: ClipboardEntry) -> String {
    return entry.comment?.title(pullRequest: entry.pullRequest) ?? entry.pullRequest?.title ?? entry.commit?.subject
      ?? entry.jiraIssue?.title ?? entry.confluence?.title ?? entry.text
  }

  /// Returns the subtext of every picker row of a clip: its kind, its pull request, commit or Jira issue, when it was
  /// copied, from which app and page, its line count and its number of `copies`.
  private static func clipMetadata(
    _ entry: ClipboardEntry, formatter: RelativeDateTimeFormatter, copies: Int = 1
  ) -> String {
    let lines = entry.text.split(separator: "\n", omittingEmptySubsequences: false).count
    let reference =
      entry.pullRequest.map { "\($0.reference) · @\($0.author) · \($0.state)" }
      ?? entry.commit.map { "\($0.reference) · \($0.author)" } ?? entry.jiraIssue?.reference
      ?? entry.confluence?.reference
    let source = entry.source.flatMap { URL(string: $0.url)?.host }
    return [
      entry.kind.label, entry.selected ? "selected" : nil, reference,
      formatter.localizedString(for: entry.date, relativeTo: Date()), appName(of: entry), source,
      lines > 1 ? "\(lines) lines" : nil, copies > 1 ? "\(copies) copies" : nil,
    ].compactMap { $0 }.joined(separator: " · ")
  }

  /// Returns the name of the app a clip was copied from, nil when unknown.
  private static func appName(of entry: ClipboardEntry) -> String? {
    return entry.app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
      .map { $0.deletingPathExtension().lastPathComponent }
  }

  /// Returns the overlays under the preview of a clip: each way to paste it, titled after its shortcut, then where
  /// and when it was copied when it has a page or pull request.
  private func clipDetails(_ entry: ClipboardEntry) -> [PickerPreview] {
    var details = options(of: entry).map { PickerPreview.text($0.text, title: $0.title) }
    let copied = Self.clipDateFormatter().localizedString(for: entry.date, relativeTo: Date())
    if let metadata = ClipDetails.text(entry, app: Self.appName(of: entry), copied: copied) {
      details.append(.text(metadata, title: "Metadata"))
    }
    return details
  }

  /// Returns the copied text of a clip with metadata, e.g. a Jira or GitHub URL, whose preview shows what is known
  /// about it, shown above the picker; nil for another clip.
  private static func clipHeader(_ entry: ClipboardEntry) -> PickerPreview? {
    guard entry.isText, !entry.redacted, entry.hasMetadata else {
      return nil
    }
    return .text(entry.text, title: "Copied text")
  }

  /// Returns the preview of a clip as copied: an image, a pull request and its description, or its text when it has
  /// several lines or ways to paste it, shown under it.
  private func clipPreview(_ entry: ClipboardEntry) -> PickerPreview? {
    if let image = entry.image.flatMap({ NSImage(contentsOfFile: $0) }) {
      return .image(image)
    }
    if let comment = entry.comment {
      return .text(comment.preview(pullRequest: entry.pullRequest), title: entry.kind.label)
    }
    if let pullRequest = entry.pullRequest {
      let updated = pullRequest.updatedAt.flatMap { ISO8601DateFormatter().date(from: $0) }.map {
        Self.clipDateFormatter().localizedString(for: $0, relativeTo: Date())
      }
      return .text(pullRequest.preview(updated: updated), title: entry.kind.label)
    }
    if let issue = entry.jiraIssue {
      return .text(issue.preview, title: entry.kind.label)
    }
    if let page = entry.confluence {
      return .text(page.preview, title: entry.kind.label)
    }
    guard entry.isText, !entry.redacted, entry.text.contains("\n") || !options(of: entry).isEmpty else {
      return nil
    }
    return .text(entry.text, title: entry.kind.label)
  }

  /// Returns the ways to paste a text clip, cached, its HTML read when not too large to convert on the main thread.
  private func options(of entry: ClipboardEntry) -> [ClipOption] {
    if let options = clipOptions[entry] {
      return options
    }
    let html = entry.html.flatMap { path -> String? in
      guard let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int,
        size <= Self.maxPreviewHTMLBytes
      else {
        return nil
      }
      return try? String(contentsOfFile: path, encoding: .utf8)
    }
    let options = ClipOptions.options(for: entry, html: html)
    clipOptions[entry] = options
    return options
  }

  private func pasteClip(_ entry: ClipboardEntry) {
    guard !alertIfRedacted(entry) else {
      return
    }
    Pasteboard.write(entry)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      KeyPoster.paste()
    }
  }

  private func copyClip(_ entry: ClipboardEntry) {
    guard !alertIfRedacted(entry) else {
      return
    }
    Pasteboard.write(entry)
    Output.alert("Copied: " + Picker.singleLine(entry.text, limit: 100))
  }

  /// Returns the icon of a clip: a thumbnail of an image, the icon of the first file, nil for text.
  private func clipIcon(_ entry: ClipboardEntry) -> NSImage? {
    let key = entry.image ?? entry.files?.first
    guard let key else {
      return nil
    }
    if let icon = clipIcons[key] {
      return icon
    }
    let icon = entry.image.flatMap { NSImage(contentsOfFile: $0) } ?? NSWorkspace.shared.icon(forFile: key)
    clipIcons[key] = icon
    return icon
  }

  // MARK: Clipboard as Markdown

  /// Replaces the clipboard with its rich text as Markdown, e.g. from Google Docs, Google Sheets or a web page, else
  /// its tab-separated text as a table. Converts in the background.
  private static func copyAsMarkdown() {
    let html = Pasteboard.general.string(forType: .html)
    let text = Pasteboard.general.string(forType: .string)
    convertToMarkdown(html: html, text: text) { markdown in
      Pasteboard.write(markdown, record: true)
      Alert.show("Copied as Markdown: " + Picker.singleLine(markdown, limit: 80))
    }
  }

  /// Replaces the clipboard's table, its HTML (e.g. Google Sheets), tab-separated or Markdown text, with CSV.
  private static func copyAsCSV() {
    let html = Pasteboard.general.string(forType: .html)
    let text = Pasteboard.general.string(forType: .string)
    DispatchQueue.global(qos: .userInitiated).async {
      let csv = CSVTable.csv(html: html, text: text)
      DispatchQueue.main.async {
        guard let csv else {
          Alert.show("Clipboard - No table to convert to CSV")
          return
        }
        Pasteboard.write(csv, record: true)
        Alert.show("Copied as CSV: " + Picker.singleLine(csv, limit: 80))
      }
    }
  }

  /// Puts `text` on the clipboard and pastes it into the focused app, without recording it: it is made of a clip the
  /// history already holds.
  private static func pasteText(_ text: String) {
    Pasteboard.write(text, record: false)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      KeyPoster.paste()
    }
  }

  /// Puts `html`, with `text` as its plain version, on the clipboard and pastes it into the focused app, without
  /// recording it.
  private static func pasteRichText(html: String, text: String) {
    Pasteboard.write(html: html, text: text)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      KeyPoster.paste()
    }
  }

  /// Converts `html`, else the content of `htmlFile`, else `text` to Markdown in the background, then calls
  /// `completion` on the main thread with it, or alerts when there is nothing to convert.
  private static func convertToMarkdown(
    html: String? = nil, htmlFile: String? = nil, text: String?, completion: @escaping (String) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let html = html ?? htmlFile.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
      let markdown = HTMLMarkdown.markdown(html: html, text: text)
      DispatchQueue.main.async {
        guard let markdown else {
          Alert.show("Clipboard - No rich text or table to convert to Markdown")
          return
        }
        completion(markdown)
      }
    }
  }

  // MARK: Clipboard scan

  /// Flags the text clip `entry`, just copied, as a possible secret when `ClipSecrets` recognizes one, moving it to the
  /// Secrets tab.
  private func flagSecret(_ entry: ClipboardEntry) {
    let rules = ClipSecrets.rules(in: entry.text)
    guard !rules.isEmpty, !entry.redacted else {
      return
    }
    clipboard.annotate(text: entry.text) { $0.secret = rules }
    Alert.show("Clipboard - Possible secret (\(rules.joined(separator: ", "))), in the Secrets tab", seconds: 3)
  }

  /// Scans the text clips of the clipboard history not flagged yet for secrets with `gitleaks`, in the background, and
  /// flags the suspicious ones, listed in the Secrets tab of the clipboard picker where ⇧⌘D deletes them all. `quiet`,
  /// for the periodic scan, only says when it flagged clips or failed.
  private func scanClipboard(quiet: Bool = false) {
    let entries = clipboard.history.entries
    let texts = entries.enumerated().filter {
      $0.element.isText && !$0.element.redacted && $0.element.secret == nil && !$0.element.isEmailAddress
    }
    guard let gitleaks = Shell.which("gitleaks") else {
      if !quiet {
        Alert.show("Clipboard scan: gitleaks is not installed, mise install gitleaks", seconds: 4)
      }
      return
    }
    if !quiet {
      Alert.show("Scanning \(texts.count) clips for secrets…")
    }
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let result = Self.runGitleaks(gitleaks, texts: texts)
      DispatchQueue.main.async {
        switch result {
        case .failure(let error):
          Output.log("Clipboard scan failed: \(error)", level: "error", logger: "clipboard")
          Alert.show("Clipboard scan failed, see logs", seconds: 4)
        case .success(let findings):
          let flagged = findings.filter { $0.index < entries.count }
          for finding in flagged {
            self?.clipboard.annotate(text: entries[finding.index].text) { $0.secret = finding.rules }
          }
          Output.log("Clipboard scan: \(flagged.count) of \(texts.count) clips flagged", logger: "clipboard")
          if !flagged.isEmpty {
            Alert.show(
              "Clipboard - \(flagged.count) possible secrets, in the Secrets tab (⇧⌘D deletes them)", seconds: 4)
          } else if !quiet {
            Alert.show("No secrets found in \(texts.count) clips")
          }
        }
      }
    }
  }

  private struct ScanFailure: Error, CustomStringConvertible {
    var description: String
  }

  /// Writes each text clip to a private temporary directory, named by its position, runs `gitleaks dir` on it and
  /// returns its findings, removing the directory. Blocks: not on the main thread.
  private static func runGitleaks(
    _ gitleaks: String, texts: [(offset: Int, element: ClipboardEntry)]
  ) -> Result<[ClipboardFinding], Error> {
    let directory = (NSTemporaryDirectory() as NSString).appendingPathComponent("nailgun-scan-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(atPath: directory) }
    do {
      try FileManager.default.createDirectory(
        atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      for (index, entry) in texts {
        let path = (directory as NSString).appendingPathComponent(String(index))
        try Data(entry.text.utf8).write(to: URL(fileURLWithPath: path))
      }
    } catch {
      return .failure(error)
    }
    let result = ProcessRunner.run(gitleaks, ClipboardScan.gitleaksArguments(directory: directory), timeout: 120)
    guard result.succeeded else {
      return .failure(ScanFailure(description: "gitleaks failed (\(result.status)): \(result.stderr)"))
    }
    return .success(ClipboardScan.findings(report: Data(result.stdout.utf8)))
  }

  /// Deletes every clip flagged as a possible secret, saying how many.
  private func deleteSecrets() {
    let secrets = clipboard.history.entries.filter { $0.secret != nil }
    for entry in secrets {
      clipboard.remove(entry)
    }
    Alert.show("Clipboard - Deleted \(secrets.count) possible secrets")
  }

  /// Returns whether `entry` is redacted, saying so since its text was never recorded.
  private func alertIfRedacted(_ entry: ClipboardEntry) -> Bool {
    if entry.redacted {
      Output.alert("Secrets are not recorded, copy it again from its app")
    }
    return entry.redacted
  }

  // MARK: Adding snippets

  /// Asks a description, an optional trigger, then the file when its directory has several, and appends `text` as a
  /// snippet.
  private func add(text: String, source: String) {
    guard text.contains(where: { !$0.isWhitespace }) else {
      Output.alert("Snippets - Nothing selected and clipboard has no text")
      return
    }
    guard let defaultFile = store.config.newSnippetsFile else {
      Output.alert("Snippets - Set snippets.newSnippetsFile in \(store.configPath)")
      return
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Description (optional), ⏎ to confirm, esc to cancel",
        rows: { query in
          let desc = query.trimmingCharacters(in: .whitespaces)
          return [
            PickerRow(text: desc.isEmpty ? "No description" : desc, subText: "Add the \(source) as a snippet", id: 0)
          ]
        },
        onChoose: { [weak self] row, query in
          guard let self, row != nil else {
            return
          }
          let desc = query.trimmingCharacters(in: .whitespaces)
          let snippet = Snippet(text: text, description: desc.isEmpty ? nil : desc)
          self.chooseTrigger(for: snippet, defaultFile: defaultFile)
        },
        message: Picker.singleLine(text, limit: 500)))
  }

  /// Asks the trigger of `snippet`, none keeping it only in the snippet picker, warning when other snippets expand
  /// from it too, then its file.
  private func chooseTrigger(for snippet: Snippet, defaultFile: String) {
    let config = store.config
    let library = store.library
    Picker.shared.show(
      PickerRequest(
        placeholder: "Trigger (optional, typed after \(config.prefix)), ⏎ to confirm, esc to cancel",
        rows: { query in
          switch SnippetTriggerCheck.check(query, library: library, prefix: config.prefix, suffix: config.suffix) {
          case .none:
            return [PickerRow(text: "No trigger", subText: "Only in the snippet picker", id: 0)]
          case .invalid(let reason):
            return [PickerRow(text: query, subText: "⚠ " + reason, id: 1)]
          case .valid(_, let typed, let clashes):
            let subText =
              clashes.isEmpty
              ? "Expands when typing " + typed
              : "⚠ Already the trigger of " + clashes.prefix(3).map { SnippetMatcher.label($0) }.joined(separator: ", ")
                + (clashes.count > 3 ? " and \(clashes.count - 3) more" : "") + ", both shown in a menu"
            return [PickerRow(text: typed.trimmingCharacters(in: .whitespacesAndNewlines), subText: subText, id: 0)]
          }
        },
        onChoose: { [weak self] row, query in
          guard let self, let row else {
            return
          }
          if row.id == 1 {
            Output.alert("Snippets - A trigger cannot contain whitespace")
            return
          }
          var snippet = snippet
          let trigger = query.trimmingCharacters(in: .whitespaces)
          snippet.trigger = trigger.isEmpty ? nil : trigger
          self.chooseFile(for: snippet, defaultFile: defaultFile)
        },
        message: snippet.description ?? Picker.singleLine(snippet.text, limit: 500)))
  }

  /// Asks the list file to append `snippet` to, or the name of a new group: the private ones of `defaultFile`'s
  /// directory first, the default, then the public ones of the first snippet directory.
  private func chooseFile(for snippet: Snippet, defaultFile: String) {
    let publicDirectory = store.config.publicDirectory
    let targets = SnippetWriter.targets(defaultFile: defaultFile, publicDirectory: publicDirectory)
    let directories = [(defaultFile as NSString).deletingLastPathComponent] + [publicDirectory].compactMap { $0 }
    let label = { (isPublic: Bool) in isPublic ? "public" : "private" }
    var newFiles: [String] = []
    Picker.shared.show(
      PickerRequest(
        placeholder: "Save the snippet to a group, private or public, or type a new group's name",
        rows: { query in
          var rows: [PickerRow] = targets.enumerated().compactMap { index, target in
            let name = SnippetLoader.groupName(file: (target.file as NSString).lastPathComponent)
            let subText = label(target.isPublic) + " · " + (target.file as NSString).abbreviatingWithTildeInPath
            return FuzzyMatcher.matches(name + " " + subText, query: query)
              ? PickerRow(text: name, subText: subText, id: index) : nil
          }
          newFiles = directories.compactMap { SnippetWriter.newGroupFile(named: query, in: $0) }
            .filter { file in !targets.contains { $0.file == file } }
          for (index, file) in newFiles.enumerated() {
            let name = SnippetLoader.groupName(file: (file as NSString).lastPathComponent)
            let isPublic = (file as NSString).deletingLastPathComponent == publicDirectory
            rows.append(
              PickerRow(
                text: "Create the \(label(isPublic)) group \(name)",
                subText: (file as NSString).abbreviatingWithTildeInPath, id: targets.count + index))
          }
          return rows
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          let index = row.id - targets.count
          if row.id < targets.count {
            self?.append(snippet, to: targets[row.id].file)
          } else if newFiles.indices.contains(index) {
            self?.append(snippet, to: newFiles[index])
          }
        }))
  }

  private func append(_ snippet: Snippet, to file: String) {
    do {
      try SnippetWriter.append(snippet, to: file)
      Output.alert("Snippets - Added to " + (file as NSString).lastPathComponent)
    } catch {
      Output.log("Could not add the snippet to \(file): \(error)", level: "error")
      Output.alert("Snippets - Failed to write " + file)
    }
  }

  // MARK: Actions

  private func registerActions() {
    automation.register("snippets.pick") { [weak self] _ in self?.run(command: "pick") }
    automation.register("snippets.pickEmoji") { [weak self] _ in self?.run(command: "pickEmoji") }
    automation.register("clipboard.pick") { [weak self] _ in self?.run(command: "clipboard") }
    automation.register("snippets.reload") { [weak self] _ in self?.store.reload() }
    automation.register("reload") { [weak self] _ in self?.reloadConfig() }
    automation.register("logs") { [weak self] _ in self?.showLogs() }
    // Minutes of history to clear, every entry without one.
    automation.register("clipboard.scan") { [weak self] _ in self?.scanClipboard() }
    automation.register("clipboard.toMarkdown") { _ in Self.copyAsMarkdown() }
    automation.register("clipboard.toCSV") { _ in Self.copyAsCSV() }
    automation.register("clipboard.clear") { [weak self] arguments in
      guard let self else {
        return
      }
      var minutes: Double?
      if case .number(let value) = arguments.first {
        minutes = value
      }
      let removed = self.clipboard.clear(lastSeconds: minutes.map { $0 * 60 })
      Alert.show("Clipboard - Cleared \(removed) " + (removed == 1 ? "entry" : "entries"))
    }
    automation.register("rebuild") { _ in Self.rebuild() }
    automation.register("rebuilding") { [weak self] _ in
      self?.rebuildAlert?.close()
      self?.rebuildAlert = Alert.show("Nailgun - Rebuilding…", seconds: 600)
    }
    automation.register("waitingForPrompt") { [weak self] _ in
      self?.rebuildAlert?.close()
      self?.rebuildAlert = Alert.show("Nailgun - Rebuilt, waiting for the prompt to close to reload", seconds: 900)
    }
    automation.register("rebuildFailed") { [weak self] _ in
      self?.rebuildAlert?.close()
      self?.rebuildAlert = nil
      Alert.show("Nailgun - Rebuild failed, see Show Logs…", seconds: 4)
    }
    automation.register("quit") { _ in Self.quit() }
    automation.register("secureInput") { _ in
      Alert.show(SecureInput.status(), seconds: 4)
    }
    automation.register("appIntents.list") { _ in
      Alert.show(AppIntentsCommand.summary(), seconds: 8)
    }
    for command in ["list", "to-1password", "to-keychain", "store-file"] {
      automation.register("secrets.\(command)") { _ in Self.openUtils(["secrets", command], tab: "secrets") }
    }
    automation.register("ssh.rotate") { _ in Self.openUtils(["ssh", "rotate"], tab: "ssh keys") }
    automation.register("snippets.addFromSelection") { [weak self] _ in
      Selection.textOrClipboard { text, source in
        self?.add(text: text, source: source)
      }
    }
  }

  /// Opens `utils <command>` in a new Herdr tab of `catchall` named `tab`, where it asks what it needs, a shell left
  /// once it ends.
  private static func openUtils(_ words: [String], tab: String) {
    let command = words.joined(separator: " ")
    DispatchQueue.global(qos: .userInitiated).async {
      let line = "~/bin/nailgun utils \(command); exec zsh -i"
      let opened = Result {
        let catchall = try SpaceStore(root: SpacesSettings.load().root).ensureCatchall()
        return try LiveHerdr().open(
          catchall, directory: Paths.expand("~"), argv: ["/bin/zsh", "-ic", line], tabName: tab, window: nil)
      }
      if case .failure(let error) = opened {
        DispatchQueue.main.async { Alert.show("Could not open utils \(command): \(error)", seconds: 6) }
      }
    }
  }

  /// Checks who holds Secure Input off the main thread, then shows it on the menu bar icon and alerts once per holder.
  private func checkSecureInput() {
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let holder = SecureInput.holder()
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        if let message = self.secureInputWatch.update(holder: holder) {
          Output.log(message, level: "warning")
          Alert.show(message, seconds: 6)
        }
        if self.status.secureInputHolder != holder {
          self.status.secureInputHolder = holder
          self.updateIcon()
        }
      }
    }
  }

  // MARK: Menu bar

  private func updateIcon() {
    menu?.update(symbolName: status.symbolName, toolTip: "nailgun · " + status.summary())
  }

  private func menuItems() -> [NSMenuItem] {
    var items: [NSMenuItem] = []
    if let started = status.started() {
      let item = NSMenuItem(title: started, action: nil, keyEquivalent: "")
      item.isEnabled = false
      items.append(item)
    }
    let summary = NSMenuItem(title: status.summary(), action: nil, keyEquivalent: "")
    summary.isEnabled = false
    items.append(summary)
    if let holder = SecureInput.holder() {
      let item = NSMenuItem(title: SecureInput.message(app: holder), action: nil, keyEquivalent: "")
      item.isEnabled = false
      items.append(item)
    }
    if !status.errors.isEmpty {
      let errors = NSMenuItem(title: "Snippet errors", action: nil, keyEquivalent: "")
      let submenu = NSMenu()
      for error in status.errors {
        submenu.addItem(ActionItem(DaemonStatus.menuTitle(error, limit: 100)) { [weak self] in self?.showErrors() })
      }
      errors.submenu = submenu
      items.append(errors)
    }
    let recent = clipboard.history.entries.prefix(5)
    if !recent.isEmpty {
      items.append(.separator())
      let header = NSMenuItem(title: "Recent Clipboard, ⌥ to copy", action: nil, keyEquivalent: "")
      header.isEnabled = false
      items.append(header)
      for entry in recent {
        if entry.redacted {
          let item = NSMenuItem(title: entry.text, action: nil, keyEquivalent: "")
          item.isEnabled = false
          items.append(item)
          continue
        }
        let paste = ActionItem(DaemonStatus.menuTitle(entry.text)) { [weak self] in self?.paste(entry) }
        paste.toolTip = DaemonStatus.menuTitle(entry.text, limit: 500)
        let copy = ActionItem("Copy: " + DaemonStatus.menuTitle(entry.text)) {
          Pasteboard.write(entry)
        }
        copy.isAlternate = true
        copy.keyEquivalentModifierMask = .option
        items.append(contentsOf: [paste, copy])
      }
    }
    items.append(.separator())
    items.append(contentsOf: commandItems())
    return items
  }

  /// Reads every config again: the snippets and nailgun.yaml's `snippets`, the hotkeys, and the module settings of
  /// nailgun.yaml and its private file, whose modules re-read them (e.g. the dictation vocabulary).
  private func reloadConfig() {
    store.reload()
    automation.reload()
    settings?.refresh()
    Alert.show("Nailgun - Reloaded the config, \(store.library.snippets.count) snippets")
  }

  /// The commands of the menu, below its status and recent clipboard: the CLI's groups, Spaces, Open, Daemon and Mesh.
  /// The launcher lists them too.
  private func commandItems() -> [NSMenuItem] {
    return groupItems() + [.separator(), spacesItem(), openItem(), .separator()] + [
      submenu(
        "Daemon",
        [
          ActionItem("Show Logs…", key: "l") { [weak self] in self?.showLogs() },
          ActionItem("Show Hotkeys…", key: "k") { [weak self] in self?.later { $0.automation.showCheatsheet() } },
          .separator(),
          ActionItem("Reload Config", key: "r") { [weak self] in self?.reloadConfig() },
          ActionItem("Rebuild and Restart") { Self.rebuild() },
          ActionItem("Quit Nailgun", key: "q") { Self.quit() },
        ])
    ] + menuItems(NailgunMenu.meshEntries(meshHosts: meshHasHosts()), items: [:])
  }

  /// Whether the `mesh` setting lists a host to link to.
  private func meshHasHosts() -> Bool {
    let mesh = settings?.value(MeshSettings.settingKey, as: MeshSettings.self)
    return !(mesh?.hosts.isEmpty ?? true)
  }

  /// The submenus of the `nailgun` CLI's groups, in its order: `apps`, `snippets`, `reminders`, `todo`, `sync`,
  /// `clipboard`, `dictation` and `utils`.
  private func groupItems() -> [NSMenuItem] {
    let expansion = ActionItem("Pause Expansion") { [weak self] in
      guard let self else {
        return
      }
      self.status.expansionPaused.toggle()
      self.buffer.reset()
      self.updateIcon()
    }
    expansion.state = status.expansionPaused ? .on : .off
    let recording = ActionItem("Pause Clipboard Recording") { [weak self] in
      guard let self else {
        return
      }
      self.status.clipboardPaused.toggle()
      self.clipboard.paused = self.status.clipboardPaused
      self.updateIcon()
    }
    recording.state = status.clipboardPaused ? .on : .off
    let selections = ActionItem("Copy Selections") { [weak self] in self?.selectionCopier.toggle() }
    selections.state = selectionCopier.enabled ? .on : .off
    selections.toolTip = "Selecting text copies it, like iTerm; `clipboard.autoCopySelection` in nailgun.yaml"
    let focusPause = ActionItem("Pause the Media When an Agent Is Focused") { [weak self] in
      self?.automation.run(action: "herdr.toggleAgentFocusPause")
    }
    let herdr = settings?.value("herdr", as: HerdrSettings.self) ?? .defaults
    focusPause.state = AgentFocusPauseSwitch().isEnabled(setting: herdr.agentFocusPausesMedia) ? .on : .off
    focusPause.toolTip = "Focusing an agent pane in Herdr pauses every machine's media, leaving it resumes it"
    let lockPause = ActionItem("Pause the Media When the Screen Locks") { [weak self] in
      self?.automation.run(action: "media.toggleLockPause")
    }
    lockPause.state = LockPauseSwitch().isEnabled ? .on : .off
    lockPause.toolTip = "Locking the screen pauses the players of this Mac"
    let machine = NSMenuItem(title: "Machine Env: \(automation.env)", action: nil, keyEquivalent: "")
    machine.isEnabled = false
    machine.toolTip = "The machineEnv setting of nailgun.yaml, `nailgun utils machine env`"
    let items: [String: NSMenuItem] = [
      "snippets.pauseExpansion": expansion,
      "media.agentFocusPause": focusPause,
      "media.lockPause": lockPause,
      "todo.installReminderImages": ActionItem("Add or Update the Nailgun Shortcuts") { Self.installReminderImages() },
      "clipboard.pauseRecording": recording,
      "clipboard.copySelections": selections,
      "dictation.fineTune": Self.fineTuneItem(),
      "dictation.import": ActionItem("Import a Dictation Database…") { Self.importDictations() },
      "utils.machine": machine,
    ]
    return menuItems(NailgunMenu.layout, items: items)
  }

  /// Returns the menu items of `entries`, see `NailgunMenu`, the daemon's own `items` by id; logs the entries naming
  /// an item or an action nailgun lacks, left out.
  private func menuItems(_ entries: [MenuEntry], items: [String: NSMenuItem]) -> [NSMenuItem] {
    return entries.compactMap { entry -> NSMenuItem? in
      switch entry {
      case .action(let title, let name):
        guard automation.hasAction(name) else {
          Output.log("The menu's \(title) runs \(name), no such action", level: "error", logger: "menu")
          return nil
        }
        return actionItem(title, name)
      case .item(let id):
        guard let item = items[id] else {
          Output.log("The menu's item \(id) is not made by the daemon", level: "error", logger: "menu")
          return nil
        }
        return item
      case .submenu(let title, let children):
        return submenu(title, menuItems(children, items: items))
      case .separator:
        return .separator()
      }
    }
  }

  /// The Spaces submenu, laid out by `SpaceMenu`.
  private func spacesItem() -> NSMenuItem {
    let commands: [NSMenuItem] =
      [actionItem("Space Commands…", "spaces.command")]
      + spaceMenuItems(
        SpaceMenu.items(SpaceCommands.all))
    return submenu("Spaces", commands)
  }

  /// Returns the menu items of the Spaces menu's `items`, see `SpaceMenu`.
  private func spaceMenuItems(_ items: [SpaceMenuItem]) -> [NSMenuItem] {
    return items.map { item in
      switch item {
      case .command(let command): return actionItem(command.title, "spaces.\(command.id)")
      case .submenu(let title, let children): return submenu(title, spaceMenuItems(children))
      case .separator: return .separator()
      }
    }
  }

  /// The Open submenu, as `nailgun open` opens them.
  private func openItem() -> NSMenuItem {
    var files: [NSMenuItem] = []
    for (index, group) in openMenuGroups().enumerated() {
      if index > 0 {
        files.append(.separator())
      }
      for entry in group {
        let item = ActionItem(entry.title) { NSWorkspace.shared.open(URL(fileURLWithPath: entry.path)) }
        item.image = NSImage(
          systemSymbolName: entry.isDirectory ? "folder" : "doc.text", accessibilityDescription: nil)
        files.append(item)
      }
    }
    return submenu("Open", files)
  }

  /// Returns a menu item titled `title` opening a submenu of `items`.
  private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    let menu = NSMenu()
    for entry in items {
      menu.addItem(entry)
    }
    item.submenu = menu
    return item
  }

  /// The Open submenu: nailgun's config directory and files, the snippet files and directories, then its data, log and
  /// sources directories.
  private func openMenuGroups() -> [[OpenMenu.Entry]] {
    let config = (store.configPath as NSString).deletingLastPathComponent
    let snippets = [store.config.newSnippetsFile].compactMap { $0 } + store.config.directories
    let other = [
      (Paths.expand(store.config.clipboard.path) as NSString).deletingLastPathComponent,
      (Log.path as NSString).deletingLastPathComponent, Paths.expand("~/.nailgun"),
    ]
    return OpenMenu.groups(
      [
        [config, Paths.expand(HotkeyConfig.defaultPath), Settings.publicPath, Settings.privatePath],
        snippets, other,
      ], home: NSHomeDirectory(), isDirectory: OpenMenu.fileSystemIsDirectory)
  }

  /// Runs `nailgun dictation fine-tune` in the background, reporting completion or failure through an alert.
  /// When the running fine-tuning started, with its estimate from the last runs, nil when none runs.
  private static var fineTuning: (started: Date, estimate: DictationFineTuneEstimate?)?

  /// Returns the menu item starting the fine-tuning, or showing its progress while it runs.
  private static func fineTuneItem() -> NSMenuItem {
    guard let progress = fineTuneProgress() else {
      return ActionItem("Fine-Tune Dictation Model") { Self.fineTuneDictation() }
    }
    return ActionItem("Fine-Tuning Dictation: \(progress)") { Alert.show("Fine-tuning dictation: \(progress)") }
  }

  /// Returns the progress of the running fine-tuning, nil when none runs.
  private static func fineTuneProgress() -> String? {
    guard let fineTuning else {
      return nil
    }
    let elapsed = Date().timeIntervalSince(fineTuning.started)
    guard let estimate = fineTuning.estimate else {
      return "\(DictationFineTuneEstimate.duration(elapsed)) so far, no earlier run to estimate from"
    }
    return estimate.progress(elapsed: elapsed)
  }

  /// Runs `nailgun dictation fine-tune` in the background, telling how long it should take from the last runs.
  private static func fineTuneDictation() {
    guard let binary = Bundle.main.executablePath, fineTuning == nil else {
      return
    }
    fineTuning = (Date(), nil)
    DispatchQueue.global(qos: .utility).async {
      let seconds =
        (try? DictationDatabase(path: DictationPaths().databasePath).fineTuneRunSeconds(
          kind: DictationFineTuneEstimate.trainKind, last: DictationFineTuneEstimate.runsAveraged)) ?? []
      let estimate = DictationFineTuneEstimate(seconds: seconds)
      DispatchQueue.main.async {
        if let started = fineTuning?.started {
          fineTuning = (started, estimate)
        }
        Alert.show("Fine-tuning dictation model…" + (estimate.map { ", \($0.expected)" } ?? ""), seconds: 4)
      }
    }
    ProcessRunner.start(binary, ["dictation", "fine-tune"], timeout: 1800) { result in
      fineTuning = nil
      if result.succeeded {
        Alert.show("Dictation model fine-tuned and installed")
      } else {
        Output.log(
          "Dictation fine-tuning failed: \(result.stdout.suffix(2000)) \(result.stderr.suffix(2000))",
          level: "error", logger: "dictation")
        Alert.show("Dictation fine-tuning failed (see logs)")
      }
    }
  }

  /// Asks for the path of another dictation database, then runs `nailgun dictation import` on it in the background.
  /// Opens the `Nailgun Reminders` shortcut in Shortcuts, to add it, as `nailgun todo images --install` does.
  private static func installReminderImages() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    ProcessRunner.start(binary, ["todo", "images", "--install"], timeout: 60) { result in
      guard result.succeeded else {
        Output.log("Nailgun Reminders install failed: \(result.stderr.suffix(2000))", level: "error", logger: "todo")
        Alert.show("Todo - Could not open the Nailgun Reminders shortcut, see logs", seconds: 5)
        return
      }
      Alert.show("Todo - " + result.stderr.trimmingCharacters(in: .whitespacesAndNewlines), seconds: 5)
    }
  }

  private static func importDictations() {
    Picker.shared.show(
      PickerRequest(
        placeholder: "Path of the dictation database to merge, e.g. another machine's dictations.sqlite",
        rows: { query in
          let path = query.trimmingCharacters(in: .whitespaces)
          return path.isEmpty
            ? [PickerRow(text: "The Machines of the Mesh", subText: "Copy their dictations over ssh", id: 1)]
            : [PickerRow(text: path, subText: "Import its dictations", id: 0)]
        },
        onChoose: { row, query in
          let path = query.trimmingCharacters(in: .whitespaces)
          guard let row, let binary = Bundle.main.executablePath else {
            return
          }
          let arguments = row.id == 1 ? ["dictation", "import", "--yes"] : ["dictation", "import", path]
          ProcessRunner.start(binary, arguments, timeout: 900) { result in
            if result.succeeded {
              Alert.show("Dictation - " + result.stdout.trimmingCharacters(in: .whitespacesAndNewlines), seconds: 5)
            } else {
              Output.log("Dictation import failed: \(result.stderr.suffix(2000))", level: "error", logger: "dictation")
              Alert.show("Dictation import failed (see logs)")
            }
          }
        }))
  }

  /// Runs `nailgun daemon rebuild` in the background, which shows the rebuilding alert, rebuilds the app and restarts this
  /// daemon, so success shows as the restart; a failure is logged here and reported by `nailgun daemon rebuild`.
  /// Runs `nailgun daemon rebuild` detached, its output in `~/Library/Logs/nailgun/rebuild.log`: it restarts this daemon,
  /// so it must not write into its pipes. It tells the daemon itself when it failed (`rebuildFailed`).
  private static func rebuild() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/nailgun/rebuild.log")
    FileManager.default.createFile(atPath: log.path, contents: nil)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: binary)
    process.arguments = ["daemon", "rebuild"]
    process.standardInput = FileHandle.nullDevice
    do {
      let output = try FileHandle(forWritingTo: log)
      process.standardOutput = output
      process.standardError = output
      try process.run()
    } catch {
      Output.log("Rebuild failed to start: \(error)", level: "error")
    }
  }

  /// Runs `nailgun daemon quit` in the background, which unloads the LaunchAgent and so stops this daemon. Exits when that
  /// fails, e.g. when not started by the LaunchAgent.
  private static func quit() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    ProcessRunner.start(binary, ["daemon", "quit"], timeout: 30) { result in
      if !result.succeeded {
        Output.log("Quit through the LaunchAgent failed, exiting: \(result.stderr.suffix(2000))", level: "error")
        exit(0)
      }
    }
  }

  /// Runs `action` once the menu is closed, so a picker or paste reaches the app that was focused.
  /// Returns a menu item running the action `name`, showing the hotkey running it too.
  private func actionItem(_ title: String, _ name: String) -> ActionItem {
    let item = ActionItem(title) { [weak self] in self?.later { $0.automation.run(action: name) } }
    item.hint = automation.chord(forAction: name).map(automation.label)
    return item
  }

  private func later(_ action: @escaping (Daemon) -> Void) {
    DispatchQueue.main.async { [weak self] in
      if let self {
        action(self)
      }
    }
  }

  private func run(command: String) {
    run(Data(#"{"command":"\#(command)"}"#.utf8))
  }

  private func paste(_ entry: ClipboardEntry) {
    // The log window makes the daemon the active app, which would receive the paste.
    if NSApp.isActive {
      NSApp.hide(nil)
    }
    Pasteboard.write(entry)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      KeyPoster.paste()
    }
  }

  private func showLogs() {
    LogWindow.shared.show(paths: [Log.path])
  }

  private func showErrors() {
    LogWindow.shared.show(paths: [Log.path], filter: LogFilter(level: .error, logger: "snippets"))
  }

  // MARK: Mesh actions

  /// Lets the other machines of the mesh run each of `MeshAction.all`.
  private func handleMeshActions(_ mesh: MeshService) {
    for action in MeshAction.all {
      let info = MeshEventInfo(
        event: action.action, summary: action.summary,
        arguments: action.arguments.map {
          .init(name: $0.name, summary: $0.summary, optional: $0.optional, listedBy: $0.listedBy)
        })
      mesh.handle(info) { [weak self] arguments, from, reply in
        let values = arguments.enumerated().map { index, argument in
          index < action.arguments.count && action.arguments[index].listedBy != nil
            ? MeshEventInfo.Argument.value(ofListed: argument) : argument
        }
        guard let converted = action.actionArguments(values) else {
          reply(["Wrong arguments for \(action.action): \(arguments)"])
          return
        }
        Output.log("\(action.action) for \(from)", logger: "mesh")
        self?.automation.run(action: action.action, arguments: converted)
        reply([])
      }
    }
  }

}
