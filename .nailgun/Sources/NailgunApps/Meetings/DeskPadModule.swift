import AppKit
import NailgunCore
import NailgunKit

/// DeskPad, a virtual display shown in a window to share a smaller desktop, see `DeskPadSettings`: DeskPad coming to
/// the front focuses the app of its display, a click on its window bringing it to the front is clicked again there,
/// an app of its display coming to the front raises its window, and the pointer leaving its display comes back next to
/// its window. Also `meetings.cycle`, focusing the next open
/// meeting app, DeskPad included, or bringing up Google Meet when none is.
package final class DeskPadModule: Module {
  package static let name = "deskpad"

  /// An on-screen window, in the coordinates of `DeskPadGeometry`.
  private struct ShownWindow {
    var id: CGWindowID
    var pid: pid_t
    var bounds: CGRect
  }

  /// Where `meetings.cycle` goes.
  private enum Target {
    case app(NSRunningApplication)
    case window(Window)
    case tab(BrowserTab)
  }

  /// Seconds between the refreshes of the DeskPad window and display while DeskPad runs.
  private static let refreshSeconds: TimeInterval = 1
  /// Seconds a click on the DeskPad window counts as the one that brought DeskPad to the front.
  private static let clickSeconds: TimeInterval = 0.8
  /// Seconds the pointer is left alone after being moved, so the move does not count as leaving again.
  private static let warpSeconds: TimeInterval = 0.25
  /// Seconds between the activation of the app of the DeskPad display and the click replayed on it.
  private static let replaySeconds: TimeInterval = 0.15

  private let context: ModuleContext
  private let queue = DispatchQueue(label: "nailgun.deskpad")
  private var settings = DeskPadSettings()
  private var geometry: DeskPadGeometry?
  /// The screen holding the DeskPad window, where the pointer leaving the display goes.
  private var windowScreen = CGRect.null
  /// The windows on the DeskPad display, front to back, DeskPad's own and nailgun's excluded.
  private var displayWindows: [ShownWindow] = []
  /// Every on-screen window, front to back.
  private var shownWindows: [ShownWindow] = []
  private var timer: Timer?
  private var moveMonitor: Any?
  private var clickMonitor: Any?
  private var lastPointer: CGPoint?
  private var warpedAt = Date.distantPast
  private var lastClick: (point: CGPoint, date: Date)?
  private var missingDisplayLogged = false

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Registers `meetings.cycle` and `deskpad.focus`, and watches DeskPad while it runs.
  package func start() {
    context.automation.register("meetings.cycle") { [weak self] _ in self?.cycle() }
    context.automation.register("deskpad.focus") { [weak self] _ in self?.focusDeskPad() }
    readSettings()
    context.settings.onChange { [weak self] in self?.readSettings() }
    context.appEvents.subscribe { [weak self] event, app in
      guard app.bundleIdentifier == MeetingApp.deskPadBundleID else {
        if event == .activated {
          self?.appActivated(app)
        }
        return
      }
      switch event {
      case .launched, .terminated: self?.update()
      case .activated: self?.deskPadActivated()
      default: break
      }
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.refresh()
    }
  }

  private func readSettings() {
    settings = context.settings.value("deskpad", as: DeskPadSettings.self) ?? DeskPadSettings()
    update()
  }

  private static var deskPad: NSRunningApplication? {
    return NSRunningApplication.runningApplications(withBundleIdentifier: MeetingApp.deskPadBundleID).first
  }

  /// Watches DeskPad while it runs and is enabled, through a timer refreshing where it shows and the pointer and
  /// click monitors of the enabled settings; stops watching otherwise.
  private func update() {
    let watching = settings.enabled && Self.deskPad != nil
    if watching, timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: Self.refreshSeconds, repeats: true) { [weak self] _ in
        self?.refresh()
      }
      refresh()
      context.log("Watching DeskPad", logger: Self.name)
    } else if !watching, let timer {
      timer.invalidate()
      self.timer = nil
      geometry = nil
      displayWindows = []
      context.log("Stopped watching DeskPad", logger: Self.name)
    }
    setMonitor(&moveMonitor, on: watching && settings.confineCursor, matching: .mouseMoved) { [weak self] event in
      self?.pointerMoved(event)
    }
    setMonitor(&clickMonitor, on: watching && settings.replayClick, matching: .leftMouseDown) { [weak self] _ in
      self?.clicked()
    }
  }

  private func setMonitor(
    _ monitor: inout Any?, on: Bool, matching mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void
  ) {
    if on, monitor == nil {
      monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler)
    } else if !on, let installed = monitor {
      NSEvent.removeMonitor(installed)
      monitor = nil
    }
  }

  // MARK: Where DeskPad shows

  /// Bounds of the DeskPad display, nil when it is not connected.
  private static func displayBounds() -> CGRect? {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    return NSScreen.screens.first { $0.localizedName == DeskPadGeometry.screenName }
      .flatMap { $0.deviceDescription[key] as? CGDirectDisplayID }.map(CGDisplayBounds)
  }

  /// Reads the on-screen windows on the background queue, then where DeskPad shows its display, nil when its window
  /// or display is missing, and calls `completion` on the main queue.
  private func refresh(_ completion: (() -> Void)? = nil) {
    guard settings.enabled, let deskPad = Self.deskPad else {
      geometry = nil
      completion?()
      return
    }
    let display = Self.displayBounds()
    if display == nil, !missingDisplayLogged {
      missingDisplayLogged = true
      context.log(
        "DeskPad runs but no screen is named \(DeskPadGeometry.screenName)", level: "warning", logger: Self.name)
    }
    let deskPadPID = deskPad.processIdentifier
    let ownPID = ProcessInfo.processInfo.processIdentifier
    queue.async { [weak self] in
      let windows = Self.shownWindows()
      let deskPadWindow = windows.filter { $0.pid == deskPadPID }.max { $0.bounds.width < $1.bounds.width }
      let geometry = deskPadWindow.flatMap { window in
        display.map { DeskPadGeometry(window: window.bounds, display: $0) }
      }
      let onDisplay =
        display.map { display in
          windows.filter {
            $0.pid != deskPadPID && $0.pid != ownPID && display.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
          }
        } ?? []
      let screen = geometry.map { Self.screenBounds(containing: CGPoint(x: $0.window.midX, y: $0.window.midY)) }
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        self.geometry = geometry
        self.windowScreen = screen ?? .null
        self.displayWindows = onDisplay
        self.shownWindows = windows
        completion?()
      }
    }
  }

  /// The on-screen windows of the regular layer, front to back.
  private static func shownWindows() -> [ShownWindow] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
      guard (info[kCGWindowLayer as String] as? Int) == 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
        let pid = info[kCGWindowOwnerPID as String] as? pid_t,
        let bounds = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }
        )
      else {
        return nil
      }
      return ShownWindow(id: id, pid: pid, bounds: bounds)
    }
  }

  /// Bounds of the display holding `point`, a null rect when none does.
  private static func screenBounds(containing point: CGPoint) -> CGRect {
    var display: CGDirectDisplayID = 0
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0 else {
      return .null
    }
    return CGDisplayBounds(display)
  }

  private static var pointer: CGPoint {
    return CGEvent(source: nil)?.location ?? .zero
  }

  // MARK: Focus

  /// Remembers a click on the DeskPad window outside its display, to click it again once its app is focused.
  private func clicked() {
    let point = Self.pointer
    if let geometry, geometry.window.contains(point), !geometry.display.contains(point) {
      lastClick = (point, Date())
    }
  }

  /// Focuses the app of the DeskPad display, once the click that may have brought DeskPad to the front is seen.
  private func deskPadActivated() {
    guard settings.enabled, settings.focusApp else {
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
      self?.refresh { self?.focusDisplayApp() }
    }
  }

  /// Focuses the window of the DeskPad display under the pointer, or the click that brought DeskPad to the front,
  /// else the frontmost one, then clicks again where that click was.
  private func focusDisplayApp() {
    guard let geometry, Self.deskPad?.isActive == true else {
      return
    }
    let pointer = Self.pointer
    let click = lastClick.flatMap { Date().timeIntervalSince($0.date) < Self.clickSeconds ? $0.point : nil }
    lastClick = nil
    let clickPoint = click.flatMap { geometry.display.contains(pointer) ? pointer : geometry.toDisplay($0) }
    let point = clickPoint ?? (geometry.display.contains(pointer) ? pointer : nil)
    guard
      let shown = point.flatMap({ point in displayWindows.first { $0.bounds.contains(point) } }) ?? displayWindows.first
    else {
      context.log("No window on the DeskPad display to focus", logger: Self.name)
      return
    }
    let replay = settings.replayClick ? clickPoint : nil
    queue.async { [weak self] in
      let window = Window.all(pid: shown.pid).first { $0.id == shown.id }
      if let window {
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
      }
      DispatchQueue.main.async {
        let app = NSRunningApplication(processIdentifier: shown.pid)
        app?.activate()
        self?.context.log(
          "DeskPad came to the front, focused \(app?.localizedName ?? "?") on its display"
            + (replay == nil ? "" : ", clicking again"), logger: Self.name)
        if let replay {
          DispatchQueue.main.asyncAfter(deadline: .now() + Self.replaySeconds) {
            Self.click(at: replay)
          }
        }
      }
    }
  }

  /// Raises the DeskPad window above the other windows when `app`, come to the front, shows its front window on the
  /// DeskPad display, without activating DeskPad, so `app` keeps the focus.
  private func appActivated(_ app: NSRunningApplication) {
    guard settings.enabled, settings.raiseOnAppSwitch, Self.deskPad != nil,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else {
      return
    }
    refresh { [weak self] in
      guard let self, let deskPad = Self.deskPad, app.isActive, self.isOnDeskPad(app) else {
        return
      }
      let deskPadPID = deskPad.processIdentifier
      guard
        let shown = self.shownWindows.filter({ $0.pid == deskPadPID }).max(by: { $0.bounds.width < $1.bounds.width })
      else {
        return
      }
      self.queue.async {
        guard let window = Window.all(pid: deskPadPID).first(where: { $0.id == shown.id }) else {
          return
        }
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        DispatchQueue.main.async {
          self.context.log(
            "\(app.localizedName ?? "?") came to the front on the DeskPad display, raised the DeskPad window",
            logger: Self.name)
        }
      }
    }
  }

  private static func click(at point: CGPoint) {
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
      CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
    }
  }

  /// Brings DeskPad to the front, which focuses the app of its display when `focusApp` is on.
  private func focusDeskPad() {
    guard let deskPad = Self.deskPad else {
      Alert.show("DeskPad is not running")
      return
    }
    deskPad.activate()
  }

  // MARK: Pointer

  /// Moves the pointer leaving the DeskPad display just outside the DeskPad window, see `DeskPadGeometry.exit`.
  private func pointerMoved(_ event: NSEvent) {
    let point = Self.pointer
    let previous = lastPointer
    lastPointer = point
    guard settings.confineCursor, let geometry, let previous, !windowScreen.isNull,
      Date().timeIntervalSince(warpedAt) > Self.warpSeconds,
      let exit = geometry.exit(
        from: previous, to: point, delta: CGVector(dx: event.deltaX, dy: event.deltaY), screen: windowScreen)
    else {
      return
    }
    CGWarpMouseCursorPosition(exit)
    CGAssociateMouseAndMouseCursorPosition(1)
    warpedAt = Date()
    lastPointer = exit
    if settings.alertOnExit {
      Alert.show("Left DeskPad", seconds: 1, on: Self.screen(bounds: windowScreen))
    }
  }

  /// The screen whose display has the bounds `bounds`, nil when none does.
  private static func screen(bounds: CGRect) -> NSScreen? {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    return NSScreen.screens.first { screen in
      (screen.deviceDescription[key] as? NSNumber).map { CGDisplayBounds($0.uint32Value) == bounds } ?? false
    }
  }

  // MARK: Meetings

  /// Focuses the meeting app after the frontmost one among the open ones, in the order of `cycle`, see `MeetingApp`:
  /// a Google Meet app window or Brave tab, DeskPad, a Zoom meeting, a Slack huddle or a Teams meeting.
  private func cycle() {
    refresh { [weak self] in
      guard let self else {
        return
      }
      let settings = self.settings
      let frontmost = NSWorkspace.shared.frontmostApplication
      let deskPad = settings.enabled && self.geometry != nil ? Self.deskPad : nil
      let onDeskPad = frontmost.map { self.isOnDeskPad($0) } ?? false
      let apps = NSWorkspace.shared.runningApplications
      BrowserSupport.queue.async {
        var targets = Self.meetingTargets(apps)
        if let deskPad {
          targets[.deskpad] = .app(deskPad)
        }
        let current = onDeskPad && deskPad != nil ? .deskpad : frontmost.flatMap { Self.meeting(of: $0, in: targets) }
        let next = MeetingCycle.next(cycle: settings.cycle, open: Set(targets.keys), current: current)
        DispatchQueue.main.async {
          guard let next, let target = targets[next] else {
            Self.bringUpGoogleMeet()
            return
          }
          self.focus(target)
        }
      }
    }
  }

  /// Brings up the Google Meet app when no meeting is open: focuses it when it runs, opens it at its home page
  /// otherwise.
  private static func bringUpGoogleMeet() {
    let running = NSWorkspace.shared.runningApplications.first { $0.localizedName == GoogleMeet.appName }
    if let running {
      running.activate()
      return
    }
    Alert.show("No meeting open, opening Google Meet")
    GoogleMeet.open(GoogleMeetLinks.homeURL)
  }

  /// Whether the frontmost window of `app` is on the DeskPad display, or `app` is DeskPad.
  private func isOnDeskPad(_ app: NSRunningApplication) -> Bool {
    if app.bundleIdentifier == MeetingApp.deskPadBundleID {
      return true
    }
    guard let geometry, let front = shownWindows.first(where: { $0.pid == app.processIdentifier }) else {
      return false
    }
    return geometry.display.contains(CGPoint(x: front.bounds.midX, y: front.bounds.midY))
  }

  /// The open meeting apps of `apps` but DeskPad. Blocks on Accessibility and Apple Events: only call it on the
  /// browsers' queue.
  private static func meetingTargets(_ apps: [NSRunningApplication]) -> [MeetingApp: Target] {
    var targets: [MeetingApp: Target] = [:]
    if let meet = apps.first(where: { $0.localizedName == GoogleMeet.appName }),
      !Window.all(pid: meet.processIdentifier).isEmpty
    {
      targets[.googleMeet] = .app(meet)
    } else if let brave = apps.first(where: { $0.bundleIdentifier == BraveModule.bundleID }),
      Accessibility.isResponsive(pid: brave.processIdentifier),
      let tab = (try? AppsCommand.tabs(app: BraveModule.appName))?.first(where: { MeetingApp.isMeetCall($0.url) })
    {
      targets[.googleMeet] = .tab(tab)
    }
    let windowed = [ZoomLinks.bundleID, MeetingApp.slackBundleID] + MeetingApp.teamsBundleIDs
    for app in apps where windowed.contains(app.bundleIdentifier ?? "") {
      guard Accessibility.isResponsive(pid: app.processIdentifier) else {
        continue
      }
      for window in Window.all(pid: app.processIdentifier) {
        if let meeting = MeetingApp.ofWindow(bundleID: app.bundleIdentifier, title: window.title),
          targets[meeting] == nil
        {
          targets[meeting] = .window(window)
        }
      }
    }
    return targets
  }

  /// The meeting of `targets` the frontmost `app` shows, nil when it shows none.
  private static func meeting(of app: NSRunningApplication, in targets: [MeetingApp: Target]) -> MeetingApp? {
    let focused = Window.focused()
    return targets.first { _, target in
      switch target {
      case .app(let meetingApp): return meetingApp.processIdentifier == app.processIdentifier
      case .window(let window): return window.pid == app.processIdentifier && window.id == focused?.id
      case .tab(let tab): return app.bundleIdentifier == BraveModule.bundleID && focused?.title == tab.title
      }
    }?.key
  }

  private func focus(_ target: Target) {
    switch target {
    case .app(let app):
      app.activate()
    case .window(let window):
      queue.async {
        window.focus()
      }
    case .tab(let tab):
      BrowserSupport.queue.async {
        do {
          _ = try AppsCommand.activateTab(app: BraveModule.appName, title: tab.title)
        } catch {
          Output.log("Could not activate the Meet tab: \(error)", level: "error", logger: Self.name)
        }
      }
    }
  }
}
