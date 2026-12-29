import AppKit
import Carbon
import CoreGraphics
import IOKit.pwr_mgt
import MeshCore
import NailgunCore
import NailgunFoundation
import NailgunKit

/// Shares this Mac's keyboard and mouse with the Macs of the mesh beside it (`MeshInputSettings`), as DuoInput does
/// between a Mac and a PC: pushing the pointer against the edge a neighbor sits beyond lends that machine the keyboard
/// and mouse, their events sent to it as `MeshInputEvent`s over the mesh and posted there, until the pointer comes
/// back through that edge, the keyboard or mouse of that Mac is used, ⌃⌥⇧⎋ is pressed, or that Mac stops answering.
package final class MeshInputModule: Module {
  package static let name = "meshInput"

  private enum Mode: Equatable {
    case local
    /// The keyboard and mouse are lent to the machine beyond `side`.
    case lending(to: String, side: MeshInputSettings.Side)
    /// The keyboard and mouse of the machine beyond `side` drive this Mac.
    case borrowing(from: String, side: MeshInputSettings.Side)
  }

  /// Marks the events this module posts, so its taps let them through.
  private static let marker: Int64 = 0x6D65_7368
  /// How long moves add up before they are sent, in seconds.
  private static let moveBatch: TimeInterval = 0.008
  /// A jump of the pointer this large, in points, is the warp to the middle, not a move.
  private static let warpJump = 400.0
  private static let escapeKey: Int64 = 53

  private let context: ModuleContext
  private var settings = MeshInputSettings()
  private var geometry = MeshInputGeometry(displays: [])
  private var mode = Mode.local {
    didSet { updateTaps() }
  }
  /// Listens, never delaying an event: the pushes against an edge here, and this Mac's own keyboard and mouse while
  /// they are lent here.
  private var watchTap: CFMachPort?
  /// Takes every event while the keyboard and mouse are lent, sending it rather than letting it through.
  private var captureTap: CFMachPort?
  private var heartbeat: Timer?
  private var lastTold = Date.distantPast
  private var lastHeard = Date()

  // Lending.
  private var enterPosition = 0.5
  private var pendingDX = 0.0
  private var pendingDY = 0.0
  private var flushScheduled = false
  private var skipMoves = 0
  private var keysDown: Set<Int> = []
  /// Where the pointer waits, hidden, while lent.
  private var parked = CGPoint.zero
  private let suppression = CGEventSource(stateID: .combinedSessionState)

  // Borrowing.
  private let source = CGEventSource(stateID: .privateState)
  private var pointer = CGPoint.zero
  private var remainderX = 0.0
  private var remainderY = 0.0
  private var pressed = MeshInputPressed()
  private var takeover = MeshInputTakeover()
  private var activity: IOPMAssertionID = 0
  private var lastActivity = Date.distantPast
  /// Where this Mac's settings and placements are kept.
  private let store = MeshInputStore()
  /// The Mac the keyboard and mouse were last shared with, whose clipboard `mesh clipboard` pastes.
  private var partner: String?

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    let info = MeshEventInfo(
      event: MeshInputEvent.event, summary: "The keyboard and mouse of a Mac beside this one, lent or given back",
      offered: false)
    context.mesh.handle(info, quiet: true) { [weak self] arguments, from, _ in
      guard let event = MeshInputEvent(arguments: arguments) else {
        Output.log("Invalid input event from \(from): \(arguments)", level: "warning", logger: "meshInput")
        return
      }
      self?.received(event, from: from)
    }
    context.automation.register("mesh.input.on") { [weak self] _ in self?.turn(on: true) }
    context.automation.register("mesh.input.off") { [weak self] _ in self?.turn(on: false) }
    context.automation.register("mesh.input.place") { [weak self] arguments in
      let values = arguments.map { argument -> String in
        switch argument {
        case .string(let text): return text
        case .number(let number): return String(Int(number))
        case .bool(let flag): return String(flag)
        }
      }
      self?.place(values)
    }
    context.automation.register("mesh.clipboard.pull") { [weak self] _ in self?.pullClipboard() }
    let clipboard = MeshEventInfo(
      event: MeshClipboard.event, summary: "Tells this Mac's kind and the text of its clipboard, to paste it there",
      reply: "Its kind (work, personal, ...) and its clipboard's text", offered: false)
    context.mesh.handle(clipboard) { _, from, reply in
      Output.log("Giving the clipboard to \(from)", level: "info", logger: "meshInput")
      reply(
        MeshClipboard.Clip(env: MachineEnv.resolved(), text: NSPasteboard.general.string(forType: .string) ?? "")
          .reply)
    }
    context.settings.onChange { [weak self] in self?.readSettings() }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.readDisplays() }
    let workspace = NSWorkspace.shared.notificationCenter
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
      workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.pause() }
    }
    DistributedNotificationCenter.default().addObserver(
      forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
    ) { [weak self] _ in self?.pause() }
    readDisplays()
    readSettings()
  }

  // MARK: Settings

  private var isOn: Bool {
    return !settings.neighbors.isEmpty && !store.isOff
  }

  private func readSettings() {
    settings = (context.settings.value(MeshInputSettings.settingKey, as: MeshInputSettings.self) ?? MeshInputSettings())
      .placing(store.neighbors)
    if !isOn {
      stop()
    }
    updateTaps()
  }

  private func readDisplays() {
    var count: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &count)
    var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
    CGGetActiveDisplayList(count, &ids, &count)
    geometry = MeshInputGeometry(displays: ids.prefix(Int(count)).map { CGDisplayBounds($0) })
  }

  /// Turns the sharing on or off here (`mesh input on`, `off`), kept across restarts; turned off, on every Mac too
  /// unless `everywhere` is false, e.g. as another Mac asked.
  private func turn(on: Bool, everywhere: Bool = true) {
    if !on {
      stop()
      if everywhere {
        context.mesh.send(MeshInputEvent.event, arguments: MeshInputEvent.disable.arguments)
      }
    }
    do {
      try store.set(off: !on)
    } catch {
      Alert.show("Mesh - Could not turn the keyboard and mouse sharing \(on ? "on" : "off"): \(error)", seconds: 6)
      return
    }
    readSettings()
    guard on else {
      Alert.show("Mesh - Not sharing the keyboard and mouse")
      return
    }
    Alert.show(
      settings.neighbors.isEmpty
        ? "Mesh - No Mac beside this one to share the keyboard and mouse with: place one with Mesh › Place a Mac "
          + "Beside This One…"
        : "Mesh - Sharing the keyboard and mouse: " + settings.text().replacingOccurrences(of: "\n", with: ", "),
      seconds: 4)
  }

  /// Gives everything back, e.g. before sleeping or once turned off.
  private func stop() {
    switch mode {
    case .lending: stopLending(at: nil, leave: true)
    case .borrowing: stopBorrowing(sending: nil)
    case .local: break
    }
  }

  /// Releases what is held before sleeping or locking: the keyboard and mouse lent come back, those borrowed let go of
  /// their keys but stay, so the password can be typed with them.
  private func pause() {
    switch mode {
    case .lending: stopLending(at: nil, leave: true)
    case .borrowing: releaseAll()
    case .local: break
    }
  }

  // MARK: Taps

  /// Runs each tap only while it has something to do, so the sharing costs nothing while off.
  private func updateTaps() {
    let watching = shouldWatch
    if watching, watchTap == nil {
      watchTap = makeTap(listening: true)
    }
    if shouldCapture, captureTap == nil {
      captureTap = makeTap(listening: false)
    }
    if let watchTap, CGEvent.tapIsEnabled(tap: watchTap) != watching {
      Output.log("Watching the pointer: \(watching ? "on" : "off")", level: "info", logger: "meshInput")
      CGEvent.tapEnable(tap: watchTap, enable: watching)
    }
    if let captureTap, CGEvent.tapIsEnabled(tap: captureTap) != shouldCapture {
      CGEvent.tapEnable(tap: captureTap, enable: shouldCapture)
    }
  }

  /// Turns on again the taps macOS turned off (too slow, or by user input) that should be on. Never turns one off:
  /// turning a tap off tells it so, which would come back here again and again.
  private func reenableTaps() {
    if shouldWatch, let watchTap, !CGEvent.tapIsEnabled(tap: watchTap) {
      CGEvent.tapEnable(tap: watchTap, enable: true)
    }
    if shouldCapture, let captureTap, !CGEvent.tapIsEnabled(tap: captureTap) {
      CGEvent.tapEnable(tap: captureTap, enable: true)
    }
  }

  /// Whether the listening tap should run: while the keyboard and mouse are here, to see a push against an edge or
  /// this Mac's own being used while lent here.
  private var shouldWatch: Bool {
    switch mode {
    case .local: return isOn
    case .borrowing: return true
    case .lending: return false
    }
  }

  /// Whether the capturing tap should run: only while the keyboard and mouse are lent.
  private var shouldCapture: Bool {
    if case .lending = mode {
      return true
    }
    return false
  }

  private func makeTap(listening: Bool) -> CFMachPort? {
    var types: [CGEventType] = [
      .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown, .rightMouseDown,
      .otherMouseDown, .scrollWheel, .keyDown, .flagsChanged,
    ]
    if !listening {
      types += [.leftMouseUp, .rightMouseUp, .otherMouseUp, .keyUp]
    }
    var mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    if !listening {
      mask |= CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)
    }
    let callback: CGEventTapCallBack = { _, type, event, info in
      let module = Unmanaged<MeshInputModule>.fromOpaque(info!).takeUnretainedValue()
      return module.tapped(type: type, event: event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: listening ? .tailAppendEventTap : .headInsertEventTap,
        options: listening ? .listenOnly : .defaultTap, eventsOfInterest: mask, callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      Output.log(
        "Could not watch the keyboard and mouse: no Accessibility access?", level: "error", logger: "meshInput")
      return nil
    }
    let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    return tap
  }

  private func tapped(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    let pass = Unmanaged.passUnretained(event)
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      reenableTaps()
      return pass
    }
    if event.getIntegerValueField(.eventSourceUserData) == Self.marker {
      return pass
    }
    switch mode {
    case .local:
      if type == .mouseMoved {
        checkCrossing(event)
      }
      return pass
    case .borrowing:
      checkTakeover(type: type, event: event)
      return pass
    case .lending:
      return forward(type: type, event: event) ? nil : pass
    }
  }

  // MARK: Lending

  private func checkCrossing(_ event: CGEvent) {
    let delta = CGVector(
      dx: event.getDoubleValueField(.mouseEventDeltaX), dy: event.getDoubleValueField(.mouseEventDeltaY))
    guard let pushed = geometry.pushed(at: event.location, delta: delta), let machine = settings.neighbors[pushed]
    else {
      return
    }
    guard
      geometry.crossing(
        at: event.location, delta: delta, neighbors: [pushed], blockCorners: settings.blockCorners) != nil
    else {
      tell("Pushed against the \(pushed.rawValue) edge toward \(machine): a display beyond, or a corner")
      return
    }
    guard held(settings.modifier, in: event.flags) else {
      tell(
        "Pushed against the \(pushed.rawValue) edge toward \(machine) without holding \(settings.modifier?.rawValue ?? "")"
      )
      return
    }
    let machines = context.mesh.status()?.machines.keys.sorted() ?? []
    guard machines.contains(machine) else {
      tell(
        "Pushed against the \(pushed.rawValue) edge toward \(machine), no machine of the mesh: "
          + (machines.isEmpty ? "no mesh node here" : machines.joined(separator: ", ")))
      return
    }
    startLending(to: machine, side: pushed, at: event.location)
  }

  /// Logs why a push did not cross, once a second at most, as a push sends many moves.
  private func tell(_ message: String) {
    guard Date().timeIntervalSince(lastTold) >= 1 else {
      return
    }
    lastTold = Date()
    Output.log(message, level: "info", logger: "meshInput")
  }

  private func held(_ modifier: MeshInputSettings.Modifier?, in flags: CGEventFlags) -> Bool {
    switch modifier {
    case nil: return true
    case .shift: return flags.contains(.maskShift)
    case .control: return flags.contains(.maskControl)
    case .option: return flags.contains(.maskAlternate)
    case .command: return flags.contains(.maskCommand)
    }
  }

  private func startLending(to machine: String, side: MeshInputSettings.Side, at point: CGPoint) {
    enterPosition = geometry.position(of: point, side: side)
    pendingDX = 0
    pendingDY = 0
    keysDown = []
    lastHeard = Date()
    mode = .lending(to: machine, side: side)
    partner = machine
    send(.enter(position: enterPosition, flags: CGEventSource.flagsState(.hidSystemState).rawValue), to: machine)
    hideCursor(near: point)
    startHeartbeat()
    Output.log("Lending the keyboard and mouse to \(machine)", level: "info", logger: "meshInput")
    if IsSecureEventInputEnabled() {
      Alert.show("Mesh - Secure input is on here: the keys may not reach \(machine)", seconds: 4)
    }
  }

  /// Takes the keyboard and mouse back, the pointer showing again at `position` along the edge, else where it left.
  private func stopLending(at position: Double?, leave: Bool) {
    guard case .lending(let machine, let side) = mode else {
      return
    }
    flushMoves()
    if leave {
      send(.leave, to: machine)
    }
    mode = .local
    heartbeat?.invalidate()
    showCursor(at: geometry.point(on: side, at: position ?? enterPosition, inset: 3))
    Output.log("Took the keyboard and mouse back from \(machine)", level: "info", logger: "meshInput")
  }

  /// Sends `event` while lending; returns whether it was taken.
  private func forward(type: CGEventType, event: CGEvent) -> Bool {
    guard case .lending(let machine, _) = mode else {
      return false
    }
    switch type {
    case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
      addMove(event)
    case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp:
      flushMoves()
      let down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type)
      send(
        .button(
          number: Int(event.getIntegerValueField(.mouseEventButtonNumber)), down: down,
          clicks: Int(event.getIntegerValueField(.mouseEventClickState))), to: machine)
    case .scrollWheel:
      flushMoves()
      let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
      let vertical: CGEventField = continuous ? .scrollWheelEventPointDeltaAxis1 : .scrollWheelEventDeltaAxis1
      let horizontal: CGEventField = continuous ? .scrollWheelEventPointDeltaAxis2 : .scrollWheelEventDeltaAxis2
      send(
        .scroll(
          dy: Int(event.getIntegerValueField(vertical)), dx: Int(event.getIntegerValueField(horizontal)),
          continuous: continuous, phase: Int(event.getIntegerValueField(.scrollWheelEventScrollPhase)),
          momentum: Int(event.getIntegerValueField(.scrollWheelEventMomentumPhase))), to: machine)
    case .keyDown, .keyUp:
      let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
      let down = type == .keyDown
      let modifiers = CGEventSource.flagsState(.hidSystemState).intersection([
        .maskControl, .maskAlternate, .maskShift, .maskCommand,
      ])
      if down, Int64(code) == Self.escapeKey, modifiers == [.maskControl, .maskAlternate, .maskShift] {
        stopLending(at: nil, leave: true)
        return true
      }
      flushMoves()
      if down {
        keysDown.insert(code)
      } else {
        keysDown.remove(code)
      }
      send(
        .key(
          code: code, down: down, autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
          flags: event.flags.rawValue), to: machine)
    case .flagsChanged:
      flushMoves()
      send(
        .flags(code: Int(event.getIntegerValueField(.keyboardEventKeycode)), flags: event.flags.rawValue), to: machine)
    default:
      guard let media = NSEvent(cgEvent: event), media.type == .systemDefined, media.subtype.rawValue == 8 else {
        return false
      }
      send(.media(data1: media.data1), to: machine)
    }
    return true
  }

  private func addMove(_ event: CGEvent) {
    if hypot(event.location.x - parked.x, event.location.y - parked.y) > 2 {
      // The pointer got attached to the mouse again: it is parked again, its move still sent.
      park()
      skipMoves = 0
    }
    if skipMoves > 0 {
      skipMoves -= 1
      return
    }
    let dx = event.getDoubleValueField(.mouseEventDeltaX)
    let dy = event.getDoubleValueField(.mouseEventDeltaY)
    guard abs(dx) <= Self.warpJump, abs(dy) <= Self.warpJump else {
      return
    }
    pendingDX += dx
    pendingDY += dy
    guard !flushScheduled else {
      return
    }
    flushScheduled = true
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.moveBatch) { [weak self] in self?.flushMoves() }
  }

  private func flushMoves() {
    flushScheduled = false
    guard case .lending(let machine, _) = mode, pendingDX != 0 || pendingDY != 0 else {
      return
    }
    send(.move(dx: pendingDX, dy: pendingDY), to: machine)
    pendingDX = 0
    pendingDY = 0
  }

  /// Hides the pointer and freezes it in the middle of its display while lent, so it shows nowhere here and its moves
  /// are never stopped by an edge. Hidden for the whole display rather than by this app (`NSCursor`), which only hides
  /// it while this app is in front.
  private func hideCursor(near point: CGPoint) {
    Self.hideInBackground()
    // Hidden before it moves, so it is never drawn where it waits.
    CGDisplayHideCursor(CGMainDisplayID())
    let display = geometry.nearest(to: point)
    parked = CGPoint(x: display.midX, y: display.midY)
    park()
  }

  /// Puts the pointer back where it is parked, detached from the mouse: a warp suppresses no events (the suppression
  /// interval 0), and the two moves after it may carry the jump.
  private func park() {
    suppression?.localEventsSuppressionInterval = 0
    CGWarpMouseCursorPosition(parked)
    CGAssociateMouseAndMouseCursorPosition(0)
    skipMoves = 2
  }

  private func showCursor(at point: CGPoint) {
    CGWarpMouseCursorPosition(point)
    CGAssociateMouseAndMouseCursorPosition(1)
    CGDisplayShowCursor(CGMainDisplayID())
  }

  /// Lets this app hide the pointer while another app is in front, through the private `SetsCursorInBackground`
  /// property of its window server connection, as Barrier and Deskflow do: once.
  private static let hideInBackground: () -> Void = {
    var done = false
    return {
      guard !done else {
        return
      }
      done = true
      typealias DefaultConnection = @convention(c) () -> Int32
      typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
      let process = UnsafeMutableRawPointer(bitPattern: -2)
      guard let connection = dlsym(process, "_CGSDefaultConnection"),
        let set = dlsym(process, "CGSSetConnectionProperty")
      else {
        Output.log("No SetsCursorInBackground: the pointer may show while lent", level: "warning", logger: "meshInput")
        return
      }
      let id = unsafeBitCast(connection, to: DefaultConnection.self)()
      let status = unsafeBitCast(set, to: SetProperty.self)(
        id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
      if status != 0 {
        Output.log("SetsCursorInBackground failed: \(status)", level: "warning", logger: "meshInput")
      }
    }
  }()

  // MARK: Borrowing

  private func received(_ event: MeshInputEvent, from machine: String) {
    switch (mode, event) {
    case (_, .place(let side)):
      placed(by: machine, at: side)
    case (_, .enter(let position, let flags)):
      startBorrowing(from: machine, position: position, flags: flags)
    case (.lending(let to, _), .back(let position)) where to == machine:
      stopLending(at: position, leave: false)
    case (.lending(let to, _), .takeover) where to == machine:
      stopLending(at: nil, leave: false)
    case (.lending(let to, let side), .refused) where to == machine:
      stopLending(at: nil, leave: false)
      askToEnable(machine, on: side)
    case (_, .enable(let side)):
      enabled(by: machine, at: side)
    case (_, .disable):
      guard !store.isOff else {
        return
      }
      turn(on: false, everywhere: false)
      Alert.show("Mesh - \(machine) turned the keyboard and mouse sharing off", seconds: 4)
    case (.lending(let to, _), .alive) where to == machine:
      lastHeard = Date()
    case (.borrowing(let from, _), _) where from == machine:
      lastHeard = Date()
      borrowed(event)
    default:
      break
    }
  }

  private func startBorrowing(from machine: String, position: Double, flags: UInt64) {
    guard isOn, let side = settings.side(of: machine) else {
      send(.refused, to: machine)
      return
    }
    if case .lending = mode {
      stopLending(at: nil, leave: true)
    }
    releaseAll()
    readDisplays()
    pressed.modifier(-1, flags: flags)
    takeover.reset()
    remainderX = 0
    remainderY = 0
    lastHeard = Date()
    mode = .borrowing(from: machine, side: side)
    partner = machine
    pointer = geometry.point(on: side, at: position, inset: 1)
    postMouse(.mouseMoved, button: .left, delta: .zero)
    startHeartbeat()
    Output.log("Borrowing the keyboard and mouse of \(machine)", level: "info", logger: "meshInput")
  }

  /// Gives the keyboard and mouse back, telling their machine `event` (e.g. that the pointer went back), else nothing.
  private func stopBorrowing(sending event: MeshInputEvent?) {
    guard case .borrowing(let machine, _) = mode else {
      return
    }
    releaseAll()
    if let event {
      send(event, to: machine)
    }
    mode = .local
    heartbeat?.invalidate()
    Output.log("Gave the keyboard and mouse back to \(machine)", level: "info", logger: "meshInput")
  }

  private func borrowed(_ event: MeshInputEvent) {
    guard case .borrowing(_, let side) = mode else {
      return
    }
    switch event {
    case .move(let dx, let dy):
      move(dx: dx, dy: dy, back: side)
    case .button(let number, let down, let clicks):
      pressed.button(number, down: down)
      postButton(number, down: down, clicks: clicks)
    case .scroll(let dy, let dx, let continuous, let phase, let momentum):
      guard
        let scroll = CGEvent(
          scrollWheelEvent2Source: source, units: continuous ? .pixel : .line, wheelCount: 2, wheel1: Int32(dy),
          wheel2: Int32(dx), wheel3: 0)
      else {
        return
      }
      scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
      scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase))
      scroll.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum))
      post(scroll, flags: pressed.flags)
    case .key(let code, let down, let autorepeat, let flags):
      pressed.key(code, down: down)
      postKey(code, down: down, flags: flags, autorepeat: autorepeat)
    case .flags(let code, let flags):
      pressed.modifier(code, flags: flags)
      postFlags(code, flags: flags)
    case .media(let data1):
      let flags = data1 & 0xFF00
      guard
        let media = NSEvent.otherEvent(
          with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
          timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: data1, data2: -1),
        let cgEvent = media.cgEvent
      else {
        return
      }
      post(cgEvent, flags: nil)
    case .held(let keys, let flags):
      for code in pressed.stale(given: keys) {
        pressed.key(code, down: false)
        postKey(code, down: false, flags: flags, autorepeat: false)
      }
    case .leave:
      stopBorrowing(sending: nil)
    case .enter, .back, .takeover, .refused, .alive, .place, .enable, .disable:
      break
    }
  }

  private func move(dx: Double, dy: Double, back: MeshInputSettings.Side) {
    remainderX += dx * settings.speed
    remainderY += dy * settings.speed
    let delta = CGVector(dx: remainderX.rounded(.towardZero), dy: remainderY.rounded(.towardZero))
    remainderX -= delta.dx
    remainderY -= delta.dy
    guard delta.dx != 0 || delta.dy != 0 else {
      return
    }
    switch geometry.move(from: pointer, by: delta, back: back, buttonsHeld: !pressed.buttons.isEmpty) {
    case .to(let point):
      pointer = point
      let button = pressed.buttons.min()
      let type: CGEventType =
        switch button {
        case nil: .mouseMoved
        case 0: .leftMouseDragged
        case 1: .rightMouseDragged
        default: .otherMouseDragged
        }
      postMouse(type, button: CGMouseButton(rawValue: UInt32(button ?? 0)) ?? .left, delta: delta)
    case .back(let position):
      stopBorrowing(sending: .back(position: position))
    }
  }

  private func checkTakeover(type: CGEventType, event: CGEvent) {
    switch type {
    case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
      let used = takeover.move(
        dx: event.getDoubleValueField(.mouseEventDeltaX), dy: event.getDoubleValueField(.mouseEventDeltaY),
        at: ProcessInfo.processInfo.systemUptime)
      if used {
        stopBorrowing(sending: .takeover)
      }
    case .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
      stopBorrowing(sending: .takeover)
    default:
      break
    }
  }

  /// Releases every button, key and modifier held here by the keyboard and mouse borrowed.
  private func releaseAll() {
    for number in pressed.buttons {
      postButton(number, down: false, clicks: 1)
    }
    for code in pressed.keys {
      postKey(code, down: false, flags: 0, autorepeat: false)
    }
    for code in pressed.modifiers {
      let flags = pressed.flags(releasing: code)
      pressed.modifier(code, flags: flags)
      postFlags(code, flags: flags)
    }
    pressed.clear()
  }

  private func postMouse(_ type: CGEventType, button: CGMouseButton, delta: CGVector) {
    guard
      let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: pointer, mouseButton: button)
    else {
      return
    }
    event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.dx))
    event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.dy))
    post(event, flags: pressed.flags)
  }

  private func postButton(_ number: Int, down: Bool, clicks: Int) {
    let type: CGEventType =
      switch number {
      case 0: down ? .leftMouseDown : .leftMouseUp
      case 1: down ? .rightMouseDown : .rightMouseUp
      default: down ? .otherMouseDown : .otherMouseUp
      }
    guard
      let event = CGEvent(
        mouseEventSource: source, mouseType: type, mouseCursorPosition: pointer,
        mouseButton: CGMouseButton(rawValue: UInt32(number)) ?? .center)
    else {
      return
    }
    event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(number))
    event.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
    post(event, flags: pressed.flags)
  }

  private func postKey(_ code: Int, down: Bool, flags: UInt64, autorepeat: Bool) {
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else {
      return
    }
    if autorepeat {
      event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    }
    post(event, flags: flags)
  }

  private func postFlags(_ code: Int, flags: UInt64) {
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: true) else {
      return
    }
    event.type = .flagsChanged
    post(event, flags: flags)
  }

  private func post(_ event: CGEvent, flags: UInt64?) {
    if let flags {
      event.flags = CGEventFlags(rawValue: flags)
    }
    event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
    event.post(tap: .cghidEventTap)
    declareActivity()
  }

  /// Wakes the displays and keeps them on as the borrowed keyboard and mouse are used, which posted events do not do
  /// by themselves; once a second at most.
  private func declareActivity() {
    guard Date().timeIntervalSince(lastActivity) >= 1 else {
      return
    }
    lastActivity = Date()
    _ = IOPMAssertionDeclareUserActivity("nailgun mesh input" as CFString, kIOPMUserActiveLocal, &activity)
  }

  // MARK: Placement

  /// Places a Mac beside this one: `arguments` its name and side (`MeshInputSettings.Side`, or `none`), else both
  /// picked among the Macs of the mesh that share their keyboard and mouse.
  private func place(_ arguments: [String]) {
    if arguments.count == 2 {
      let side = MeshInputSettings.Side(rawValue: arguments[1])
      guard side != nil || arguments[1] == "none" else {
        Alert.show("Mesh - No edge \(arguments[1]): left, right, top, bottom or none", seconds: 4)
        return
      }
      place(arguments[0], at: side)
      return
    }
    context.mesh.request(MeshRouter.eventsEvent, timeout: 2) { [weak self] replies in
      let macs = replies.filter { reply in
        reply.arguments.contains { MeshEventInfo.parse($0)?.event == MeshInputEvent.event }
      }.map(\.from).sorted()
      self?.pickMac(among: macs)
    }
  }

  private func pickMac(among macs: [String]) {
    guard !macs.isEmpty else {
      Alert.show(
        "Mesh - No other Mac of the mesh shares its keyboard and mouse: is it linked, on this nailgun?", seconds: 5)
      return
    }
    let rows = macs.indices.map { index -> PickerRow in
      let side = settings.side(of: macs[index]).map { " · on the \($0.rawValue)" } ?? ""
      return PickerRow(text: macs[index] + side, id: index)
    }
    let request = PickerRequest(
      placeholder: "The Mac to place beside this one",
      rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
      onChoose: { [weak self] row, _ in
        if let row {
          self?.pickSide(of: macs[row.id])
        }
      })
    Picker.shared.show(request)
  }

  private func pickSide(of machine: String) {
    let choices: [(String, MeshInputSettings.Side?)] = [
      ("On the left", .left), ("On the right", .right), ("Above", .top), ("Below", .bottom),
      ("Not beside this Mac", nil),
    ]
    let rows = choices.indices.map { PickerRow(text: choices[$0].0, id: $0) }
    let request = PickerRequest(
      placeholder: "Where \(machine) sits, from this Mac",
      rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
      onChoose: { [weak self] row, _ in
        if let row {
          self?.place(machine, at: choices[row.id].1)
        }
      })
    Picker.shared.show(request)
  }

  /// Places `machine` beyond the `side` edge here, nil taking it away, and tells it to place this Mac across.
  private func place(_ machine: String, at side: MeshInputSettings.Side?) {
    do {
      try store.place(machine, at: side)
    } catch {
      Alert.show("Mesh - Could not place \(machine): \(error)", seconds: 6)
      return
    }
    send(.place(side: side?.opposite), to: machine)
    readSettings()
    Alert.show(
      side.map { "Mesh - \(machine) is on the \($0.rawValue) of this Mac, which is on its \($0.opposite.rawValue)" }
        ?? "Mesh - \(machine) is no longer beside this Mac", seconds: 4)
  }

  /// Places `machine` as it placed this Mac, beyond the `side` edge here.
  /// Asks whether to turn the sharing on at `machine`, on `side` of this Mac, which took no keyboard and mouse from
  /// it, then asks it to.
  private func askToEnable(_ machine: String, on side: MeshInputSettings.Side) {
    let rows = [
      PickerRow(text: "Share the keyboard and mouse with \(machine)", id: 0), PickerRow(text: "Cancel", id: 1),
    ]
    Picker.shared.show(
      PickerRequest(
        placeholder:
          "\(machine), on the \(side.rawValue) of this Mac, does not share the keyboard and mouse: turn it on there?",
        rows: { _ in rows },
        onChoose: { [weak self] row, _ in
          guard row?.id == 0 else {
            return
          }
          self?.send(.enable(side: side.opposite), to: machine)
          Alert.show(
            "Mesh - Turning the keyboard and mouse sharing on at \(machine): push the pointer again", seconds: 4)
        }))
  }

  /// Turns the sharing on here as `machine` asked, placing it on `side` of this Mac.
  private func enabled(by machine: String, at side: MeshInputSettings.Side) {
    do {
      try store.set(off: false)
      try store.place(machine, at: side)
    } catch {
      Alert.show("Mesh - Could not share the keyboard and mouse with \(machine): \(error)", seconds: 6)
      return
    }
    readSettings()
    Alert.show(
      "Mesh - Sharing the keyboard and mouse with \(machine), on the \(side.rawValue) of this Mac, as it asked",
      seconds: 4)
  }

  private func placed(by machine: String, at side: MeshInputSettings.Side?) {
    do {
      try store.place(machine, at: side)
    } catch {
      Alert.show("Mesh - Could not place \(machine): \(error)", seconds: 6)
      return
    }
    readSettings()
    Alert.show(
      side.map { "Mesh - \(machine) placed itself on the \($0.rawValue) of this Mac" }
        ?? "Mesh - \(machine) is no longer beside this Mac", seconds: 4)
  }

  // MARK: Clipboard

  /// Pastes here the clipboard of the Mac the keyboard and mouse were last shared with (else the only Mac beside this
  /// one), asking first when the two are not the same kind (work, personal), so nothing crosses by itself.
  private func pullClipboard() {
    let neighbors = Set(settings.neighbors.values)
    guard let machine = partner ?? (neighbors.count == 1 ? neighbors.first : nil) else {
      Alert.show("Mesh - No Mac to take the clipboard from: share the keyboard and mouse with one first", seconds: 4)
      return
    }
    context.mesh.request(MeshClipboard.event, to: machine, timeout: MeshClipboard.timeout) { replies in
      guard let reply = replies.first(where: { $0.from == machine }),
        let clip = MeshClipboard.Clip(reply: reply.arguments)
      else {
        Alert.show("Mesh - \(machine) did not give its clipboard", seconds: 4)
        return
      }
      guard !clip.text.isEmpty else {
        Alert.show("Mesh - The clipboard of \(machine) holds no text", seconds: 4)
        return
      }
      let here = MachineEnv.resolved()
      guard clip.asks(here: here) else {
        Self.paste(clip, from: machine)
        return
      }
      Self.confirm(clip, from: machine, here: here)
    }
  }

  /// Asks before pasting `clip` from a Mac of another kind, its first line shown.
  private static func confirm(_ clip: MeshClipboard.Clip, from machine: String, here: String) {
    let rows = [PickerRow(text: "Paste it here", id: 0), PickerRow(text: "Cancel", id: 1)]
    let request = PickerRequest(
      placeholder: "Paste the clipboard of \(machine), a \(clip.env) Mac, on this \(here) one?",
      rows: { _ in rows },
      onChoose: { row, _ in
        if row?.id == 0 {
          paste(clip, from: machine)
        }
      },
      message: clip.preview())
    Picker.shared.show(request)
  }

  private static func paste(_ clip: MeshClipboard.Clip, from machine: String) {
    guard Pasteboard.write(clip.text, record: true) else {
      Alert.show("Mesh - Could not put the clipboard of \(machine) here", seconds: 4)
      return
    }
    KeyPoster.paste()
  }

  // MARK: Heartbeat

  /// Tells the other Mac, every `heartbeatSeconds`, this one is still there (and, lending, the keys still down), and
  /// gives up once it says nothing for `silenceSeconds`.
  private func startHeartbeat() {
    heartbeat?.invalidate()
    heartbeat = Timer.scheduledTimer(withTimeInterval: MeshInputEvent.heartbeatSeconds, repeats: true) {
      [weak self] _ in
      self?.beat()
    }
  }

  private func beat() {
    let silent = Date().timeIntervalSince(lastHeard) > MeshInputEvent.silenceSeconds
    switch mode {
    case .lending(let machine, _):
      if silent {
        stopLending(at: nil, leave: true)
        Alert.show("Mesh - \(machine) stopped answering: the keyboard and mouse are back", seconds: 4)
        return
      }
      send(.held(keys: keysDown.sorted(), flags: CGEventSource.flagsState(.hidSystemState).rawValue), to: machine)
    case .borrowing(let machine, _):
      if silent {
        stopBorrowing(sending: nil)
        Output.log("\(machine) stopped sending: its keyboard and mouse let go", level: "warning", logger: "meshInput")
        return
      }
      send(.alive, to: machine)
    case .local:
      heartbeat?.invalidate()
    }
  }

  private func send(_ event: MeshInputEvent, to machine: String) {
    context.mesh.send(MeshInputEvent.event, arguments: event.arguments, to: machine)
  }
}
