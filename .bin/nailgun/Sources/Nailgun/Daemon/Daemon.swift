import AppKit
import NailgunCore

/// `nailgun daemon`: expands snippets as they are typed, records the clipboard, and runs the commands
/// written on stdin, one JSON object per line, e.g. `{"command":"pick"}`. Stdin is only read when the daemon runs in
/// a terminal or is started by another program, and the daemon exits when it closes. As `Nailgun.app` started by its
/// LaunchAgent with `daemon --standalone`, it never reads stdin.
final class Daemon {
  private let store: SnippetStore
  private let clipboard = ClipboardMonitor()
  private var buffer = TypingBuffer()
  private var monitor: KeyMonitor?
  private var lastCopyKey: Date?
  /// Icons of the image and files clips by path, read once.
  private var clipIcons: [String: NSImage] = [:]
  private var menu: StatusMenu?
  private let automation = Automation()
  private var modules: [Module] = []
  private var status = DaemonStatus()

  /// Name of the distributed notifications carrying commands from `nailgun send` and `nailgun action`, their object
  /// being the JSON command, e.g. `{"command":"action","name":"cheatsheet"}`.
  static let commandNotification = Notification.Name("dev.nailgun.command")

  private let standalone: Bool
  private var commandObserver: NSObjectProtocol?

  init(configPath: String, standalone: Bool) {
    store = SnippetStore(configPath: configPath)
    self.standalone = standalone
  }

  /// Runs the daemon until stdin closes, or forever when `standalone`, e.g. started by its LaunchAgent.
  static func run(configPath: String, standalone: Bool) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let daemon = Daemon(configPath: configPath, standalone: standalone)
    daemon.start()
    withExtendedLifetime(daemon) {
      app.run()
    }
  }

  private func start() {
    store.onReload = { [weak self] in
      guard let self else {
        return
      }
      self.buffer.reset()
      self.clipboard.configure(self.store.config.clipboard)
      self.status.snippetCount = self.store.library.snippets.count
      self.status.errors = self.store.library.errors
      self.status.reloadedAt = Date()
      self.updateIcon()
    }
    menu = StatusMenu(items: { [weak self] in self?.menuItems() ?? [] })
    Alert.show("Nailgun - Starting…")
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
      onClick: { [weak self] in self?.buffer.reset() })
    if !monitor.start() {
      Output.log(
        "Could not monitor the keyboard, allow Nailgun in Privacy & Security → Accessibility", level: "error")
    }
    self.monitor = monitor
    registerActions()
    let context = ModuleContext(
      automation: automation, settings: Settings(), appEvents: AppEvents(), contexts: AppContexts())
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
    case "pickGroup":
      pickGroup()
    case "pickEmoji":
      let name = store.config.emojiGroup
      showSnippets(SnippetMatcher.inGroup(store.library.snippets, name: name), placeholder: name, withoutGroup: true)
    case "clipboard":
      pickClipboard()
    case "add":
      add(text: object["text"] as? String ?? "", source: object["source"] as? String ?? "selection")
    case "reload":
      store.reload()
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
    expand(match.snippet, trigger: match.trigger)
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
      }
    }
  }

  /// Pastes `text` with its placeholders replaced, then restores the clipboard.
  private func insert(_ text: String) {
    let rendered = SnippetMatcher.render(text, values: .current(clipboard: Pasteboard.text()))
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
    Picker.shared.show(
      PickerRequest(
        placeholder: placeholder,
        rows: { query in
          snippets.enumerated().compactMap { index, snippet in
            guard SnippetMatcher.matchesQuery(snippet, query: query) else {
              return nil
            }
            return Self.snippetRow(snippet, id: index, withoutGroup: withoutGroup)
          }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.paste(snippets[row.id])
          }
        },
        onCopy: { [weak self] row in self?.copy(snippets[row.id]) }))
  }

  private static func snippetRow(_ snippet: Snippet, id: Int, withoutGroup: Bool) -> PickerRow {
    let triggers = (snippet.shown ?? snippet.triggers).joined(separator: " ")
    return PickerRow(
      text: SnippetMatcher.label(snippet, withoutGroup: withoutGroup),
      subText: triggers + "  " + SnippetMatcher.preview(snippet), id: id)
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
    resolve(snippet) { text in
      let rendered = SnippetMatcher.render(text, values: .current(clipboard: Pasteboard.text()))
      let copied = rendered.text + rendered.trailing
      Pasteboard.write(copied, record: true)
      Output.alert("Copied: " + Picker.singleLine(copied, limit: 100))
    }
  }

  /// Shows every snippet, with a tab per group above them, `All` first.
  private func showSnippetTabs() {
    let all = store.library.snippets
    let tabs = SnippetMatcher.tabs(all)
    var tab = SnippetMatcher.allTab
    var snippets = all
    Picker.shared.show(
      PickerRequest(
        placeholder: "Snippets: ←/→ switch groups, ⇥ finds one",
        rows: { query in
          snippets.enumerated().compactMap { index, snippet in
            guard SnippetMatcher.matchesQuery(snippet, query: query) else {
              return nil
            }
            return Self.snippetRow(snippet, id: index, withoutGroup: tab != SnippetMatcher.allTab)
          }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.paste(snippets[row.id])
          }
        },
        onCopy: { [weak self] row in self?.copy(snippets[row.id]) },
        tabs: tabs,
        onTab: { index in
          tab = tabs[index]
          snippets = SnippetMatcher.inTab(all, tab: tab)
        }))
  }

  private func pickGroup() {
    let groups = SnippetMatcher.groups(store.library.snippets)
    Picker.shared.show(
      PickerRequest(
        placeholder: "Snippet groups",
        rows: { query in
          groups.enumerated().compactMap { index, group in
            SnippetMatcher.groupMatchesQuery(group, query: query)
              ? PickerRow(text: group.name, subText: "\(group.count) snippets", id: index) : nil
          }
        },
        onChoose: { [weak self] row, _ in
          guard let self, let row else {
            return
          }
          let name = groups[row.id].name
          self.showSnippets(
            SnippetMatcher.inGroup(self.store.library.snippets, name: name), placeholder: name, withoutGroup: true)
        }))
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

  private func pickClipboard() {
    var entries = clipboard.history.entries
    var kind: ClipboardKind?
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    Picker.shared.show(
      PickerRequest(
        placeholder: "Clipboard history: ←/→ or ⇥ switch types, fn⌫ deletes, ⌘S saves as a snippet",
        rows: { [weak self] query in
          entries = (self?.clipboard.history.entries ?? entries).filter { kind == nil || $0.kind == kind }
          return entries.enumerated().compactMap { index, entry in
            guard SnippetMatcher.matchesWords(entry.text, query: query) else {
              return nil
            }
            let app = entry.app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
              .map { $0.deletingPathExtension().lastPathComponent }
            let lines = entry.text.split(separator: "\n", omittingEmptySubsequences: false).count
            let details = [
              formatter.localizedString(for: entry.date, relativeTo: Date()), app, lines > 1 ? "\(lines) lines" : nil,
            ].compactMap { $0 }
            return PickerRow(
              text: entry.text, subText: details.joined(separator: " · "), id: index, icon: self?.clipIcon(entry))
          }
        },
        onChoose: { [weak self] row, _ in
          guard let self, let row, !self.alertIfRedacted(entries[row.id]) else {
            return
          }
          Pasteboard.write(entries[row.id])
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            KeyPoster.paste()
          }
        },
        onCopy: { [weak self] row in
          guard let self, !self.alertIfRedacted(entries[row.id]) else {
            return
          }
          Pasteboard.write(entries[row.id])
          Output.alert("Copied: " + Picker.singleLine(entries[row.id].text, limit: 100))
        },
        onDelete: { [weak self] row in
          self?.clipboard.remove(entries[row.id])
        },
        onSave: { [weak self] row in
          guard let self, !self.alertIfRedacted(entries[row.id]), entries[row.id].isText else {
            return
          }
          self.add(text: entries[row.id].text, source: "clipboard")
        },
        preview: { row in
          let entry = entries[row.id]
          if let image = entry.image.flatMap({ NSImage(contentsOfFile: $0) }) {
            return .image(image)
          }
          return entry.isText && !entry.redacted && entry.text.contains("\n") ? .text(entry.text) : nil
        },
        tabs: ClipboardKind.tabs,
        onTab: { index in kind = ClipboardKind.ofTab(index) }))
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

  /// Returns whether `entry` is redacted, saying so since its text was never recorded.
  private func alertIfRedacted(_ entry: ClipboardEntry) -> Bool {
    if entry.redacted {
      Output.alert("Secrets are not recorded, copy it again from its app")
    }
    return entry.redacted
  }

  // MARK: Adding snippets

  /// Asks a description, then the file when its directory has several, and appends `text` as a snippet.
  private func add(text: String, source: String) {
    guard text.contains(where: { !$0.isWhitespace }) else {
      Output.alert("Snippets - Nothing selected and clipboard has no text")
      return
    }
    guard let defaultFile = store.config.newSnippetsFile else {
      Output.alert("Snippets - Set newSnippetsFile in \(store.configPath)")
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
          let files = SnippetWriter.targetFiles(defaultFile: defaultFile)
          if files.count == 1 {
            self.append(snippet, to: files[0])
            return
          }
          Picker.shared.show(
            PickerRequest(
              placeholder: "Save the snippet to",
              rows: { query in
                files.enumerated().compactMap { index, file in
                  let name = SnippetLoader.groupName(file: (file as NSString).lastPathComponent)
                  return SnippetMatcher.matchesWords(name + " " + file, query: query)
                    ? PickerRow(text: name, subText: (file as NSString).abbreviatingWithTildeInPath, id: index) : nil
                }
              },
              onChoose: { row, _ in
                if let row {
                  self.append(snippet, to: files[row.id])
                }
              }))
        },
        message: Picker.singleLine(text, limit: 500)))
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
    automation.register("snippets.pickGroup") { [weak self] _ in self?.run(command: "pickGroup") }
    automation.register("snippets.pickEmoji") { [weak self] _ in self?.run(command: "pickEmoji") }
    automation.register("clipboard.pick") { [weak self] _ in self?.run(command: "clipboard") }
    automation.register("snippets.reload") { [weak self] _ in self?.store.reload() }
    automation.register("reload") { [weak self] _ in
      self?.store.reload()
      self?.automation.reload()
      Alert.show("Nailgun - Reloaded")
    }
    automation.register("logs") { [weak self] _ in self?.showLogs() }
    // Minutes of history to clear, every entry without one.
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
    automation.register("snippets.addFromSelection") { [weak self] _ in
      Selection.textOrClipboard { text, source in
        self?.add(text: text, source: source)
      }
    }
  }

  // MARK: Menu bar

  private func updateIcon() {
    menu?.update(symbolName: status.symbolName, toolTip: "nailgun · " + status.summary())
  }

  private func menuItems() -> [NSMenuItem] {
    var items: [NSMenuItem] = []
    let summary = NSMenuItem(title: status.summary(), action: nil, keyEquivalent: "")
    summary.isEnabled = false
    items.append(summary)
    if !status.errors.isEmpty {
      let errors = NSMenuItem(title: "Snippet errors", action: nil, keyEquivalent: "")
      let submenu = NSMenu()
      for error in status.errors {
        submenu.addItem(ActionItem(DaemonStatus.menuTitle(error, limit: 100)) { [weak self] in self?.showErrors() })
      }
      errors.submenu = submenu
      items.append(errors)
    }
    items.append(.separator())
    items.append(contentsOf: [
      ActionItem("Pick Snippet…") { [weak self] in self?.later { $0.run(command: "pick") } },
      ActionItem("Pick by Group…") { [weak self] in self?.later { $0.run(command: "pickGroup") } },
      ActionItem("Pick Emoji…") { [weak self] in self?.later { $0.run(command: "pickEmoji") } },
      ActionItem("Clipboard History…") { [weak self] in self?.later { $0.run(command: "clipboard") } },
    ])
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
    items.append(contentsOf: [expansion, recording, .separator()])
    items.append(ActionItem("Reload Snippets", key: "r") { [weak self] in self?.store.reload() })
    items.append(ActionItem("Rebuild and Restart") { Self.rebuild() })
    items.append(ActionItem("Show Logs…", key: "l") { [weak self] in self?.showLogs() })
    items.append(
      ActionItem("Show Hotkeys…", key: "k") { [weak self] in self?.later { $0.automation.showCheatsheet() } })
    let open = NSMenuItem(title: "Open", action: nil, keyEquivalent: "")
    let files = NSMenu()
    for (index, group) in openMenuGroups().enumerated() {
      if index > 0 {
        files.addItem(.separator())
      }
      for entry in group {
        let item = ActionItem(entry.title) { NSWorkspace.shared.open(URL(fileURLWithPath: entry.path)) }
        item.image = NSImage(
          systemSymbolName: entry.isDirectory ? "folder" : "doc.text", accessibilityDescription: nil)
        files.addItem(item)
      }
    }
    open.submenu = files
    items.append(open)
    return items
  }

  /// The Open submenu: nailgun's config folder and files, the snippet files and folders, then its data, log and
  /// sources folders.
  private func openMenuGroups() -> [[OpenMenu.Entry]] {
    let config = (store.configPath as NSString).deletingLastPathComponent
    let snippets = [store.config.newSnippetsFile].compactMap { $0 } + store.config.directories
    let other = [
      (Paths.expand(store.config.clipboard.path) as NSString).deletingLastPathComponent,
      (Log.path as NSString).deletingLastPathComponent, Paths.expand("~/.bin/nailgun"),
    ]
    return OpenMenu.groups(
      [
        [config, Paths.expand(HotkeyConfig.defaultPath), Settings.publicPath, store.configPath, Settings.privatePath],
        snippets, other,
      ], home: NSHomeDirectory(), isDirectory: OpenMenu.fileSystemIsDirectory)
  }

  /// Runs `nailgun reload` in the background, which rebuilds the app and restarts this daemon, so success shows as the
  /// restart and only a failure is reported.
  private static func rebuild() {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    Output.alert("Nailgun - Rebuilding…")
    ProcessRunner.start(binary, ["reload"], timeout: 600) { result in
      if !result.succeeded {
        Output.log("Rebuild failed: \(result.stdout.suffix(2000)) \(result.stderr.suffix(2000))", level: "error")
        Output.alert("Nailgun - Rebuild failed, see Show Logs…")
      }
    }
  }

  /// Runs `action` once the menu is closed, so a picker or paste reaches the app that was focused.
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
    LogWindow.shared.show(paths: store.config.logFiles)
  }

  private func showErrors() {
    LogWindow.shared.show(paths: store.config.logFiles, filter: LogFilter(level: .error, logger: "snippets"))
  }
}
