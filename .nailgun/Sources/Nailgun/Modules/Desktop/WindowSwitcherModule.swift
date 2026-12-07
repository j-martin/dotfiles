import AppKit
import ApplicationServices
import NailgunCore

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func setSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError

/// The ⌘Tab switcher, see `WindowSwitcherSettings`: ⌘Tab and ⌘⇧Tab go through the running apps like macOS, most
/// recently used first, and the selected app's windows, hidden and minimized ones included, show as a column crossing
/// the row at the selected app, like the XrossMediaBar; ↓ and ↑ pick a window, ← and → an app, ⌘1 to ⌘9 jump to one, typing filters the apps and windows, Esc cancels, and releasing ⌘ goes
/// to the selection. The macOS switcher is turned off while it is on.
final class WindowSwitcherModule: Module {
  static let name = "windowSwitcher"

  /// The macOS symbolic hot keys of ⌘Tab and ⌘⇧Tab.
  private static let systemHotKeys: [Int32] = [1, 2]
  private static let tabKey: Int64 = 48
  /// The key codes of 1 to 9, for ⌘1 to ⌘9.
  private static let numberKeys: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

  private let context: ModuleContext
  private var settings = WindowSwitcherSettings()
  private var recency = AppRecency()
  private var tap: CFMachPort?
  private var state: WindowSwitcherState?
  /// The windows read for the open switcher, by ID, to focus the chosen one.
  private var windows: [UInt32: Window] = [:]
  /// Increased on every opening, so the windows read for an earlier one are dropped.
  private var generation = 0
  private let panel = WindowSwitcherPanel()
  private let thumbnails = WindowThumbnails()
  /// Raises the previewed windows off the main thread, in order.
  private let previewQueue = DispatchQueue(label: "nailgun.windowSwitcher.preview", qos: .userInteractive)
  /// The window raised for the selection, so it is raised once.
  private var previewed: UInt32?
  /// The focused window when the switcher opened, raised back on Esc.
  private var original: Window?

  required init(context: ModuleContext) {
    self.context = context
  }

  /// Follows the app activations and installs the ⌘Tab event tap when on.
  func start() {
    if let front = NSWorkspace.shared.frontmostApplication {
      recency.activated(front.processIdentifier)
    }
    context.appEvents.subscribe { [weak self] event, app in
      switch event {
      case .activated: self?.recency.activated(app.processIdentifier)
      case .terminated: self?.recency.terminated(app.processIdentifier)
      default: break
      }
    }
    readSettings()
    context.settings.onChange { [weak self] in self?.readSettings() }
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.setSystemSwitcher(enabled: true)
    }
  }

  private func readSettings() {
    settings = context.settings.value("windowSwitcher", as: WindowSwitcherSettings.self) ?? WindowSwitcherSettings()
    if settings.enabled, tap == nil, !installTap() {
      context.log("Could not install the ⌘Tab event tap", level: "error", logger: Self.name)
      return
    }
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: settings.enabled)
    }
    setSystemSwitcher(enabled: !settings.enabled)
  }

  private func setSystemSwitcher(enabled: Bool) {
    for hotKey in Self.systemHotKeys {
      let error = setSymbolicHotKeyEnabled(hotKey, enabled)
      if error != .success {
        context.log("Could not turn the macOS ⌘Tab \(enabled ? "on" : "off"): \(error.rawValue)", logger: Self.name)
      }
    }
  }

  private func installTap() -> Bool {
    let mask =
      (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
      | (1 << CGEventType.flagsChanged.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, info in
      let module = Unmanaged<WindowSwitcherModule>.fromOpaque(info!).takeUnretainedValue()
      return module.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(mask), callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      return false
    }
    self.tap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    return true
  }

  /// Handles a key event of the tap, returning whether it is swallowed.
  private func handle(type: CGEventType, event: CGEvent) -> Bool {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let tap, settings.enabled {
        CGEvent.tapEnable(tap: tap, enable: true)
      }
      return false
    case .flagsChanged:
      if state != nil, !event.flags.contains(.maskCommand) {
        commit()
      }
      return false
    case .keyDown:
      return keyDown(event)
    case .keyUp:
      return state != nil
    default:
      return false
    }
  }

  private func keyDown(_ event: CGEvent) -> Bool {
    if KeyPoster.isOwn(event) {
      return false
    }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags
    let shift = flags.contains(.maskShift)
    if keyCode == Self.tabKey, flags.contains(.maskCommand), !flags.contains(.maskControl),
      !flags.contains(.maskAlternate)
    {
      if state == nil {
        open(reverse: shift)
      } else if shift {
        update { $0.previousApp() }
      } else {
        update { $0.nextApp() }
      }
      return true
    }
    guard state != nil else {
      return false
    }
    switch keyCode {
    case 53: cancel()
    case 36, 76: commit()
    case 123: update { $0.previousApp() }
    case 124: update { $0.nextApp() }
    case 126: update { $0.previousWindow() }
    case 125: update { $0.nextWindow() }
    case 51: update { $0.deleteBackward() }
    case let code where Self.numberKeys.contains(code):
      let index = Self.numberKeys.firstIndex(of: code) ?? 0
      update { $0.selectApp(at: index) }
    default:
      let text = Self.characters(event)
      if !text.isEmpty {
        update { $0.type(text) }
      }
    }
    return true
  }

  private static func characters(_ event: CGEvent) -> String {
    var length = 0
    var characters = [UniChar](repeating: 0, count: 8)
    event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &characters)
    let text = String(utf16CodeUnits: characters, count: length)
    let printable = text.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    return printable ? text : ""
  }

  private func open(reverse: Bool) {
    let own = ProcessInfo.processInfo.processIdentifier
    let running = NSWorkspace.shared.runningApplications.filter {
      $0.activationPolicy == .regular && $0.processIdentifier != own && !$0.isTerminated
    }
    let byPid = Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
    let apps = recency.sorted(running.map(\.processIdentifier)).compactMap { pid in
      byPid[pid].map { SwitcherApp(pid: pid, name: $0.localizedName ?? "") }
    }
    state = WindowSwitcherState(apps: apps, reverse: reverse)
    previewed = nil
    original = nil
    previewQueue.async {
      let focused = Window.focused()
      DispatchQueue.main.async { [weak self] in
        self?.original = focused
      }
    }
    windows = [:]
    generation += 1
    thumbnails.reset()
    render()
    readWindows(of: apps.map(\.pid), generation: generation)
  }

  /// Reads the windows of the apps in the background, the slow part, showing each app's once read.
  private func readWindows(of pids: [Int32], generation: Int) {
    DispatchQueue.global(qos: .userInteractive).async {
      DispatchQueue.concurrentPerform(iterations: pids.count) { index in
        let pid = pids[index]
        let found = Window.all(pid: pid).map { window in
          let minimized = (Accessibility.value(window.element, kAXMinimizedAttribute) as Bool?) == true
          return (window, SwitcherWindow(id: window.id, title: window.title, isMinimized: minimized))
        }
        DispatchQueue.main.async { [weak self] in
          guard let self, self.generation == generation, self.state != nil else {
            return
          }
          for (window, item) in found {
            self.windows[item.id] = window
          }
          self.update { $0.setWindows(found.map(\.1), of: pid) }
        }
      }
    }
  }

  private func update(_ change: (inout WindowSwitcherState) -> Void) {
    guard var current = state else {
      return
    }
    change(&current)
    state = current
    render()
  }

  private func render() {
    guard let state else {
      return
    }
    let selected = state.selectedApp
    if settings.thumbnails, let selected {
      thumbnails.load(selected.windows.map(\.id)) { [weak self] in self?.render() }
    }
    panel.show(state, thumbnail: { [thumbnails] id in thumbnails.image(of: id) })
    preview(state)
  }

  /// Raises the selected window, or the selected app's front window, above the others without activating its app,
  /// so the apps' order is left alone; minimized windows and hidden apps are left as they are. The overlays stay above
  /// it.
  private func preview(_ state: WindowSwitcherState) {
    let id: UInt32?
    switch state.target {
    case .window(_, let windowID): id = windowID
    case .app: id = state.selectedApp?.windows.first?.id
    case nil: id = nil
    }
    guard let id, id != previewed, let window = windows[id],
      state.selectedApp?.windows.first(where: { $0.id == id })?.isMinimized == false,
      NSRunningApplication(processIdentifier: window.pid)?.isHidden == false
    else {
      return
    }
    previewed = id
    previewQueue.async {
      AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
    }
  }

  /// Closes the switcher without switching, raising back the window that was in front.
  private func cancel() {
    let front = original
    close()
    if let front {
      previewQueue.async {
        AXUIElementPerformAction(front.element, kAXRaiseAction as CFString)
      }
    }
  }

  private func commit() {
    let target = state?.target
    let chosen = windows
    close()
    guard let target else {
      return
    }
    previewQueue.async {
      switch target {
      case .app(let pid):
        guard let app = NSRunningApplication(processIdentifier: pid) else {
          return
        }
        app.unhide()
        app.activate()
      case .window(let pid, let id):
        NSRunningApplication(processIdentifier: pid)?.unhide()
        guard let window = chosen[id] else {
          NSRunningApplication(processIdentifier: pid)?.activate()
          return
        }
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        window.focus()
      }
    }
  }

  private func close() {
    thumbnails.keep(Set(windows.keys))
    state = nil
    windows = [:]
    panel.hide()
  }
}
