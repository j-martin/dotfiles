import AppKit
import ApplicationServices
import NailgunCore
import NailgunKit

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func setSymbolicHotKeyEnabled(_ hotKey: Int32, _ isEnabled: Bool) -> CGError

/// The ⌘Tab switcher, see `WindowSwitcherSettings`: ⌘Tab and ⌘⇧Tab go through the running apps like macOS, most
/// recently used first, and the selected app's windows, hidden and minimized ones included, show as a column crossing
/// the row at the selected app, like the XrossMediaBar, each with when it was last switched to; ↓ and ↑ pick a window, ← and → an app, ⌘1 to ⌘9 jump to one, typing filters the
/// apps and windows, the pointer moving over an app or a window selects it, a click goes to it, ⌘Q quits the selected app, ⌘Space opens the launcher instead, Esc cancels, and releasing ⌘ goes to the selection. The selection is focused while picking,
/// without counting in the order of the next ⌘Tab: only the app it ends on does. The macOS switcher is turned off
/// while it is on.
package final class WindowSwitcherModule: Module {
  package static let name = "windowSwitcher"

  /// The macOS symbolic hot keys of ⌘Tab and ⌘⇧Tab.
  private static let systemHotKeys: [Int32] = [1, 2]
  private static let tabKey: Int64 = 48
  private static let qKey: Int64 = 12
  private static let spaceKey: Int64 = 49
  /// The key codes of 1 to 9, for ⌘1 to ⌘9.
  private static let numberKeys: [Int64] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

  private let context: ModuleContext
  private var settings = WindowSwitcherSettings()
  private var recency = AppRecency()
  private var windowRecency = WindowRecency()
  /// Leaves out the activations of the selection being focused while picking.
  private var pause = SwitcherPause()
  private lazy var focusWatcher = FocusedWindowWatcher { [weak self] id in
    guard let self, !self.pause.isPaused() else {
      return
    }
    self.windowRecency.focused(id)
  }
  private var tap: CFMachPort?
  private var state: WindowSwitcherState?
  /// The windows read for the open switcher, by ID, to focus the chosen one.
  private var windows: [UInt32: Window] = [:]
  /// Increased on every opening, so the windows read for an earlier one are dropped.
  private var generation = 0
  private let panel = WindowSwitcherPanel()
  /// Raises the previewed windows off the main thread, in order.
  private let previewQueue = DispatchQueue(label: "nailgun.windowSwitcher.preview", qos: .userInteractive)
  /// What was focused for the selection, so it is focused once.
  private var previewed: SwitcherTarget?
  /// Drops the queued previews a later selection made stale, so moving fast (the pointer sweeping the row) never
  /// leaves a backlog of apps to focus once the switcher closes.
  private let latestPreview = LatestOnly()
  /// The focused window when the switcher opened, focused back on Esc.
  private var original: Window?
  /// The frontmost app when the switcher opened, activated back on Esc when its window is unknown.
  private var originalApp: Int32?

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Follows the app activations and installs the ⌘Tab event tap when on.
  package func start() {
    panel.onClick = { [weak self] click in self?.clicked(click) }
    panel.onHover = { [weak self] click in self?.hovered(click) }
    NotificationCenter.default.addObserver(forName: LauncherOpening.notification, object: nil, queue: .main) {
      [weak self] notification in
      guard let self, self.state != nil, let opening = notification.object as? LauncherOpening else {
        return
      }
      MainActor.assumeIsolated {
        opening.closeFirst = { [weak self] show in self?.cancel(then: show) }
      }
    }
    if let front = NSWorkspace.shared.frontmostApplication {
      recency.activated(front.processIdentifier)
      focusWatcher.activated(front.processIdentifier)
    }
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
      focusWatcher.watch(app.processIdentifier)
    }
    context.appEvents.subscribe { [weak self] event, app in
      guard let self else {
        return
      }
      switch event {
      case .activated:
        let counted = !self.pause.isPaused()
        if counted {
          self.recency.activated(app.processIdentifier)
        }
        self.trace("activated \(Self.describe(app.processIdentifier)), \(counted ? "counted" : "left out")")
        self.focusWatcher.activated(app.processIdentifier)
      case .launched:
        self.focusWatcher.watch(app.processIdentifier)
      case .terminated:
        self.recency.terminated(app.processIdentifier)
        self.focusWatcher.forget(app.processIdentifier)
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
    case Self.qKey where flags.contains(.maskCommand): quitSelected()
    case Self.spaceKey where flags.contains(.maskCommand): openLauncher()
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
    trace("open: " + apps.map(\.name).joined(separator: ", "))
    pause.pause()
    previewed = nil
    original = nil
    originalApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
    previewQueue.async {
      let focused = Window.focused()
      DispatchQueue.main.async { [weak self] in
        self?.original = focused
      }
    }
    windows = [:]
    generation += 1
    render()
    readWindows(of: apps.map(\.pid), generation: generation)
  }

  /// Reads the windows of the apps in the background, the slow part, showing each app's once read.
  private func readWindows(of pids: [Int32], generation: Int) {
    let recency = windowRecency
    DispatchQueue.global(qos: .userInteractive).async {
      DispatchQueue.concurrentPerform(iterations: pids.count) { index in
        let pid = pids[index]
        let found = Window.all(pid: pid).map { window in
          let minimized = (Accessibility.value(window.element, kAXMinimizedAttribute) as Bool?) == true
          let id = window.id
          return (
            window,
            SwitcherWindow(id: id, title: window.title, isMinimized: minimized, lastFocused: recency.lastFocused(id))
          )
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

  /// Quits the selected app (⌘Q) like the macOS switcher, which stays open on the next app, closed once none is left.
  private func quitSelected() {
    guard let pid = state?.selectedApp?.pid else {
      return
    }
    NSRunningApplication(processIdentifier: pid)?.terminate()
    update { $0.remove(pid: pid) }
    if state?.apps.isEmpty == true {
      cancel()
    }
  }

  private func update(byPointer: Bool = false, _ change: (inout WindowSwitcherState) -> Void) {
    guard var current = state else {
      return
    }
    change(&current)
    state = current
    render(byPointer: byPointer)
  }

  private func render(byPointer: Bool = false) {
    guard let state else {
      return
    }
    panel.show(state, byPointer: byPointer)
    preview(state)
  }

  /// The window the selection goes to: the selected one, or the selected app's front window.
  private static func shownWindow(_ state: WindowSwitcherState) -> UInt32? {
    switch state.target {
    case .window(_, let windowID): return windowID
    case .app: return state.selectedApp?.windows.first?.id
    case nil: return nil
    }
  }

  /// Focuses the selected window, or the selected app's front window, so the app being picked is the active one; the
  /// pause keeps it out of the apps' order. Minimized windows and hidden apps are left as they are. The overlays stay
  /// above it.
  private func preview(_ state: WindowSwitcherState) {
    guard let target = state.target, target != previewed, let app = state.selectedApp,
      let running = NSRunningApplication(processIdentifier: app.pid), !running.isHidden
    else {
      return
    }
    previewed = target
    let shown = Self.shownWindow(state)
    let window = shown.flatMap { id in
      app.windows.first(where: { $0.id == id })?.isMinimized == false ? windows[id] : nil
    }
    let ticket = latestPreview.next()
    let latest = latestPreview
    trace("preview \(app.name)\(window == nil ? " (activating the app)" : " (window \(shown ?? 0))")")
    previewQueue.async {
      guard latest.isLatest(ticket) else {
        return
      }
      if let window {
        window.focus()
      } else {
        running.activate()
      }
    }
  }

  /// Selects the app, or window of the selected app, under the pointer, as moving to it with the keys would.
  private func hovered(_ click: WindowSwitcherPanel.Click) {
    guard let current = state else {
      return
    }
    var moved = current
    switch click {
    case .app(let index) where index != current.appIndex: moved.selectApp(at: index)
    case .app: return
    case .window(let index): moved.selectWindow(at: index)
    }
    guard moved != current else {
      return
    }
    update(byPointer: true) { $0 = moved }
  }

  /// Goes to the clicked app, or window of the selected app, as releasing ⌘ on it would.
  private func clicked(_ click: WindowSwitcherPanel.Click) {
    guard state != nil else {
      return
    }
    update { state in
      switch click {
      case .app(let index): state.selectApp(at: index)
      case .window(let index): state.selectWindow(at: index)
      }
    }
    commit()
  }

  /// Opens the launcher, as ⌘Space does outside the switcher, which closes it first (`LauncherOpening`).
  private func openLauncher() {
    trace("launcher")
    context.automation.run(action: LauncherModule.name)
  }

  /// Closes the switcher without switching, focusing back the window, or app, that was in front, then runs `then` on
  /// the main thread.
  private func cancel(then: (@MainActor () -> Void)? = nil) {
    trace("cancel")
    let front = original
    let frontApp = originalApp
    close {
      if let front {
        front.focus()
      } else if let frontApp {
        NSRunningApplication(processIdentifier: frontApp)?.activate()
      }
      if let then {
        DispatchQueue.main.async { then() }
      }
    }
  }

  private func commit() {
    let target = state?.target
    let shown = state.flatMap(Self.shownWindow)
    let chosen = windows
    trace("commit \(state?.selectedApp?.name ?? "nothing")")
    if let target {
      switch target {
      case .app(let pid), .window(let pid, _): recency.activated(pid)
      }
    }
    if let shown {
      windowRecency.focused(shown)
    }
    close {
      guard let target else {
        return
      }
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

  /// Logs a step of the switcher at the debug level, to follow what changes the apps' order.
  private func trace(_ message: String) {
    context.log(message, level: "debug", logger: Self.name)
  }

  private static func describe(_ pid: Int32) -> String {
    return "\(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?") (\(pid))"
  }

  /// Hides the switcher, then runs `finally` (the focus it ends on) after the previews still running. The activations
  /// are counted again only once they are all done, so none of them changes the apps' order.
  private func close(finally: @escaping @Sendable () -> Void = {}) {
    state = nil
    windows = [:]
    _ = latestPreview.next()
    panel.hide()
    previewQueue.async {
      finally()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.state == nil else {
          return
        }
        self.trace("previews done, activations count again in 1 s")
        self.pause.resume()
      }
    }
  }
}
