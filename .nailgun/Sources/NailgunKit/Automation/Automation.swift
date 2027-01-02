import AppKit
import NailgunCore
import NailgunFoundation

/// Runs the hotkeys of `~/.config/nailgun/hotkeys.yaml`: global ones, the ones of the frontmost app, and modes. Named
/// actions are the native ones of `actions`.
package final class Automation {
  package typealias Action = ([ActionArgument]) -> Void

  private let path: String
  private var config = HotkeyConfig()
  private var actions: [String: Action] = [:]
  private var watcher: FileWatcher?
  private var globalIDs: [UInt32] = []
  private var appIDs: [UInt32] = []
  private var modeIDs: [UInt32] = []
  private var mode: (HotkeyMode, Alert)?
  private var activation: NSObjectProtocol?
  /// The frontmost `passThrough` app getting the hyper chords, nil when none is.
  private var passingThrough: NSRunningApplication?
  /// The app frontmost before the `passThrough` one, the one its release chord activates.
  private var previousApp: NSRunningApplication?
  private var releaseID: UInt32?
  private var releasedAt = Date.distantPast

  package init(path: String = HotkeyConfig.defaultPath) {
    self.path = Paths.expand(path)
  }

  /// Whether an action is registered as `name`.
  package func hasAction(_ name: String) -> Bool {
    return actions[name] != nil
  }

  /// Registers the native action `name`.
  package func register(_ name: String, _ action: @escaping Action) {
    actions[name] = action
  }

  /// Loads the hotkeys, then reloads them when their file changes.
  package func start() {
    registerBuiltins()
    reload()
    watcher = FileWatcher(paths: [(path as NSString).deletingLastPathComponent]) { [weak self] changed in
      guard let self, changed.contains(where: { ($0 as NSString).lastPathComponent == "hotkeys.yaml" }) else {
        return
      }
      self.reload()
    }
    activation = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] notification in
      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      self?.activated(app)
    }
    activated(NSWorkspace.shared.frontmostApplication)
  }

  /// Runs the named action `name`, e.g. from the command line.
  package func run(action name: String, arguments: [ActionArgument] = []) {
    guard let action = actions[name] else {
      Output.log("Unknown action \(name)", level: "error")
      Alert.show("Unknown action \(name)")
      return
    }
    action(arguments)
  }

  /// Number of global and app hotkeys loaded.
  package private(set) var hotkeyCount = 0
  /// This machine's env when the hotkeys were loaded, e.g. `work`.
  package private(set) var env = MachineEnv.fallback

  /// Reads the hotkeys again, as done when their file changes, and caches this machine's env for the shell.
  package func reload() {
    do {
      env = machineEnv()
      config = try HotkeyConfig.read(path: path)
    } catch {
      Output.log("Could not read \(path), keeping the previous hotkeys: \(error)", level: "error")
      Alert.show("Hotkeys - invalid \((path as NSString).lastPathComponent), see logs")
      return
    }
    exitMode()
    HotkeyCenter.shared.unregister(globalIDs)
    registerGlobals()
    enableAppBindings()
    if passingThrough != nil {
      registerRelease()
    }
    let count = config.global.count + config.apps.values.map(\.count).reduce(0, +)
    hotkeyCount = count
    Output.log("Loaded \(count) hotkeys and \(config.modes.count) modes")
  }

  /// Returns this machine's env, caching it for the shell's `MISE_ENV`, else the fallback one, logging why.
  private func machineEnv() -> String {
    do {
      let env = try MachineEnv.current()
      try MachineEnv.write(env)
      return env
    } catch {
      Output.log("Could not read the machine env, using \(MachineEnv.fallback): \(error)", level: "error")
      return MachineEnv.fallback
    }
  }

  /// Registers the global bindings and the triggers of the modes, but the hyper ones while a `passThrough` app is
  /// frontmost.
  private func registerGlobals() {
    let triggers = config.modes.filter { passes($0.trigger) }
    globalIDs =
      register(config.global)
      + triggers.compactMap { mode in
        register(mode.trigger, description: mode.name + " mode") { [weak self] in self?.enter(mode) }
      }
  }

  /// Whether `chord` is registered now: always, but a hyper one while a `passThrough` app is frontmost.
  private func passes(_ chord: KeyChord) -> Bool {
    return passingThrough == nil || !config.isHyper(chord)
  }

  private func register(_ bindings: [HotkeyBinding]) -> [UInt32] {
    return bindings.filter { passes($0.chord) }.compactMap { binding in
      register(binding.chord, description: binding.label) { [weak self] in self?.perform(binding) }
    }
  }

  private func register(_ chord: KeyChord, description: String, handler: @escaping () -> Void) -> UInt32? {
    guard let id = HotkeyCenter.shared.register(chord, handler: handler) else {
      Output.log("Could not register \(chord.label) (\(description)), already taken", level: "warning")
      return nil
    }
    return id
  }

  private func enableAppBindings() {
    HotkeyCenter.shared.unregister(appIDs)
    appIDs = []
    guard mode == nil, let app = NSWorkspace.shared.frontmostApplication else {
      return
    }
    let names = [app.localizedName, AppSwitcher.displayName(app)].compactMap { $0 }
    if let bindings = names.lazy.compactMap({ self.config.apps[$0] }).first {
      appIDs = register(bindings)
    }
  }

  // MARK: Modes

  private func enter(_ mode: HotkeyMode) {
    exitMode()
    // The bindings of the mode take over the chords of the global and app ones while it is active.
    HotkeyCenter.shared.unregister(globalIDs + appIDs)
    globalIDs = []
    appIDs = []
    let overlay = mode.overlay(hyper: config.hyper)
    let alert = Alert.show(mode.overlayDelay > 0 ? mode.name + " Mode" : overlay, seconds: 120)
    self.mode = (mode, alert)
    if mode.overlayDelay > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + mode.overlayDelay) { [weak alert] in alert?.update(overlay) }
    }
    for binding in mode.bindings {
      let handler: () -> Void = { [weak self] in
        Alert.show(binding.label, seconds: 0.75)
        if binding.exitsMode {
          self?.exitMode()
        }
        self?.perform(binding)
      }
      let bare = KeyChord(modifiers: binding.chord.modifiers.subtracting(config.hyper), key: binding.chord.key)
      modeIDs += [binding.chord, bare].compactMap { HotkeyCenter.shared.register($0, handler: handler) }
    }
    for key in ["escape", "q"] {
      if let id = HotkeyCenter.shared.register(
        KeyChord(modifiers: [], key: key),
        handler: { [weak self] in
          self?.exitMode()
        })
      {
        modeIDs.append(id)
      }
    }
  }

  /// Leaves the active mode, e.g. on a click anywhere, nothing without one.
  package func exitMode() {
    guard let (_, alert) = mode else {
      return
    }
    alert.close()
    mode = nil
    HotkeyCenter.shared.unregister(modeIDs)
    modeIDs = []
    registerGlobals()
    enableAppBindings()
  }

  // MARK: Pass through

  /// Passes the hyper chords through to `app` when it is a `passThrough` app, else stops passing them through,
  /// remembering it as the app its release chord goes back to.
  private func activated(_ app: NSRunningApplication?) {
    guard let app else {
      enableAppBindings()
      return
    }
    if config.passesThrough(app.bundleIdentifier) {
      guard passingThrough?.processIdentifier != app.processIdentifier else {
        return
      }
      exitMode()
      HotkeyCenter.shared.unregister(globalIDs + appIDs)
      appIDs = []
      passingThrough = app
      registerGlobals()
      registerRelease()
      Output.log("Passing the hyper chords through to \(app.bundleIdentifier ?? "?")", logger: "hotkeys")
      Alert.show(
        "\(app.localizedName ?? "App") gets hyper, \(config.label(config.passThrough.release)) leaves it", seconds: 2)
      return
    }
    previousApp = app
    if passingThrough != nil {
      passingThrough = nil
      HotkeyCenter.shared.unregister(globalIDs + (releaseID.map { [$0] } ?? []))
      releaseID = nil
      registerGlobals()
      Output.log("Handling the hyper chords again", logger: "hotkeys")
    }
    enableAppBindings()
  }

  private func registerRelease() {
    HotkeyCenter.shared.unregister(releaseID.map { [$0] } ?? [])
    releaseID = register(config.passThrough.release, description: "Leave the pass through app") { [weak self] in
      self?.release()
    }
  }

  /// Gives the focus back to the app frontmost before the `passThrough` one, else to the Finder.
  private func release() {
    releasedAt = Date()
    let previous = previousApp.flatMap { $0.isTerminated ? nil : $0 }
    let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    Output.log("Leaving the pass through app for \((previous ?? finder)?.bundleIdentifier ?? "?")", logger: "hotkeys")
    (previous ?? finder)?.activate()
  }

  /// Seconds the event tap waits for the release hotkey before releasing itself, in case the pass through app
  /// grabbed the global hotkeys.
  private static let releaseFallbackSeconds = 0.2

  /// Releases the `passThrough` app when `key` is its release chord and its hotkey did not fire, e.g. when the app
  /// disabled the global hotkeys while frontmost, like remote desktop apps can.
  package func noticeKey(_ key: KeyMonitor.Key) {
    let release = config.passThrough.release
    guard passingThrough != nil, KeyCodes.code(for: release.key).map(Int64.init) == key.keyCode,
      key.modifiers == release.modifiers
    else {
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseFallbackSeconds) { [weak self] in
      guard let self, self.passingThrough != nil, Date().timeIntervalSince(self.releasedAt) > 1 else {
        return
      }
      Output.log("The release hotkey did not fire, releasing from the key monitor", level: "warning", logger: "hotkeys")
      self.release()
    }
  }

  // MARK: Actions

  private func perform(_ binding: HotkeyBinding) {
    switch binding.action {
    case .app(let names):
      AppSwitcher.launchOrCycleFocus(firstOf: names)
    case .cycleApps(let names):
      AppSwitcher.launchOrCycleApps(names)
    case .position(let positions, let ultraWide):
      WindowActions.position(positions, ultraWide: ultraWide)
    case .remap(let chord):
      guard let code = KeyCodes.code(for: chord.key) else {
        return
      }
      var flags: CGEventFlags = []
      for modifier in chord.modifiers {
        switch modifier {
        case .cmd: flags.insert(.maskCommand)
        case .alt: flags.insert(.maskAlternate)
        case .ctrl: flags.insert(.maskControl)
        case .shift: flags.insert(.maskShift)
        }
      }
      KeyPoster.press(CGKeyCode(code), flags: flags)
    case .named(let name, let arguments):
      run(action: name, arguments: arguments)
    }
  }

  private func registerBuiltins() {
    register("cheatsheet") { [weak self] _ in self?.showCheatsheet() }
    register("windows.pushUp") { _ in WindowActions.push(dx: 0, dy: -1) }
    register("windows.pushDown") { _ in WindowActions.push(dx: 0, dy: 1) }
    register("windows.pushLeft") { _ in WindowActions.push(dx: -1, dy: 0) }
    register("windows.pushRight") { _ in WindowActions.push(dx: 1, dy: 0) }
    register("windows.previousScreen") { _ in WindowActions.previousScreen() }
    register("display.brightness") { arguments in
      guard let level = arguments.first?.number else {
        return
      }
      do {
        try SystemCommand.Brightness.set(Float(level))
      } catch {
        Output.log("Could not set the brightness: \(error)", level: "error")
      }
    }
  }

  /// Returns `chord` as shown to people, e.g. `Hyper-Shift-J`.
  package func label(_ chord: KeyChord) -> String {
    return config.label(chord)
  }

  /// Returns the hotkey running the action `name`, nil without one.
  package func chord(forAction name: String) -> KeyChord? {
    return config.chord(forAction: name)
  }

  /// Returns the keys running the action `name`, e.g. `Hyper-Space, then D`, nil without any (see
  /// `HotkeyConfig.shortcut`).
  package func shortcut(forAction name: String) -> String? {
    return config.shortcut(forAction: name)
  }

  /// Shows every hotkey in the picker, the global ones, the ones of the frontmost app and of the modes, and runs the
  /// one picked.
  package func showCheatsheet() {
    var sections: [(String, [HotkeyBinding])] = [("Global", config.global)]
    if let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
      let bindings = config.apps[name] ?? AppSwitcher.displayName(app).flatMap({ config.apps[$0] })
    {
      sections.append((name, bindings))
    }
    sections += config.modes.map { ("\($0.name) mode, \(config.label($0.trigger)) then", $0.bindings) }
    let rows = sections.flatMap { section, bindings in bindings.map { (section, $0) } }
    let config = config
    Picker.shared.show(
      PickerRequest(
        placeholder: "Hotkeys",
        rows: { query in
          rows.enumerated().compactMap { index, row in
            let (section, binding) = row
            let text = binding.label
            let subText =
              section + " · "
              + (section.hasSuffix("then") ? binding.chord.key.uppercased() : config.label(binding.chord))
            return FuzzyMatcher.matches(text + " " + subText, query: query)
              ? PickerRow(text: text, subText: subText, id: index) : nil
          }
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            return
          }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self?.perform(rows[row.id].1)
          }
        }))
  }
}
