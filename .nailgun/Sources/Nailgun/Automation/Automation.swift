import AppKit
import NailgunCore

/// Runs the hotkeys of `~/.config/nailgun/hotkeys.yaml`: global ones, the ones of the frontmost app, and modes. Named
/// actions are the native ones of `actions`.
final class Automation {
  typealias Action = ([ActionArgument]) -> Void

  private let path: String
  private var config = HotkeyConfig()
  private var actions: [String: Action] = [:]
  private var watcher: FileWatcher?
  private var globalIDs: [UInt32] = []
  private var appIDs: [UInt32] = []
  private var modeIDs: [UInt32] = []
  private var mode: (HotkeyMode, Alert)?
  private var activation: NSObjectProtocol?

  init(path: String = HotkeyConfig.defaultPath) {
    self.path = Paths.expand(path)
  }

  /// Registers the native action `name`.
  func register(_ name: String, _ action: @escaping Action) {
    actions[name] = action
  }

  /// Loads the hotkeys, then reloads them when their file changes.
  func start() {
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
    ) { [weak self] _ in
      self?.enableAppBindings()
    }
  }

  /// Runs the named action `name`, e.g. from the command line.
  func run(action name: String, arguments: [ActionArgument] = []) {
    guard let action = actions[name] else {
      Output.log("Unknown action \(name)", level: "error")
      Alert.show("Unknown action \(name)")
      return
    }
    action(arguments)
  }

  /// Number of global and app hotkeys loaded.
  private(set) var hotkeyCount = 0

  /// Reads the hotkeys again, as done when their file changes.
  func reload() {
    do {
      config = try HotkeyConfig.read(path: path)
    } catch {
      Output.log("Could not read \(path), keeping the previous hotkeys: \(error)", level: "error")
      Alert.show("Hotkeys - invalid \((path as NSString).lastPathComponent), see logs")
      return
    }
    exitMode()
    HotkeyCenter.shared.unregister(globalIDs)
    globalIDs =
      register(config.global)
      + config.modes.compactMap { mode in
        register(mode.trigger, description: mode.name + " mode") { [weak self] in self?.enter(mode) }
      }
    enableAppBindings()
    let count = config.global.count + config.apps.values.map(\.count).reduce(0, +)
    hotkeyCount = count
    Output.log("Loaded \(count) hotkeys and \(config.modes.count) modes")
  }

  private func register(_ bindings: [HotkeyBinding]) -> [UInt32] {
    return bindings.compactMap { binding in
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
    self.mode = (mode, Alert.show(mode.name + " Mode", seconds: 120))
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
  func exitMode() {
    guard let (_, alert) = mode else {
      return
    }
    alert.close()
    mode = nil
    HotkeyCenter.shared.unregister(modeIDs)
    modeIDs = []
    globalIDs =
      register(config.global)
      + config.modes.compactMap { mode in
        register(mode.trigger, description: mode.name + " mode") { [weak self] in self?.enter(mode) }
      }
    enableAppBindings()
  }

  // MARK: Actions

  private func perform(_ binding: HotkeyBinding) {
    switch binding.action {
    case .app(let name):
      AppSwitcher.launchOrCycleFocus(name)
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

  /// Shows every hotkey in the picker, the global ones, the ones of the frontmost app and of the modes, and runs the
  /// one picked.
  func showCheatsheet() {
    var sections: [(String, [HotkeyBinding])] = [("Global", config.global)]
    if let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
      let bindings = config.apps[name] ?? AppSwitcher.displayName(app).flatMap({ config.apps[$0] })
    {
      sections.append((name, bindings))
    }
    sections += config.modes.map { ("\($0.name) mode, \($0.trigger.label) then", $0.bindings) }
    let rows = sections.flatMap { section, bindings in bindings.map { (section, $0) } }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Hotkeys",
        rows: { query in
          rows.enumerated().compactMap { index, row in
            let (section, binding) = row
            let text = binding.label
            let subText =
              section + " · " + (section.hasSuffix("then") ? binding.chord.key.uppercased() : binding.chord.label)
            return SnippetMatcher.matchesWords(text + " " + subText, query: query)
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
