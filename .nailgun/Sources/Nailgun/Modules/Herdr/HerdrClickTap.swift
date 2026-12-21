import AppKit
import CoreGraphics
import NailgunCore
import NailgunKit

/// Cmd-click in Herdr goes to the `jm-open-file` mod's `link.js` for what Herdr detects as a link. Herdr skips bare
/// filenames and cannot tell a mod where a click was, so when `link.js` did not run, this opens the word under the
/// pointer. The click itself is left to Herdr, the tap only listens. A cmd-click on the window of another app, which
/// leaves Herdr frontmost, is ignored, and so is one whose link brought another app in front of Herdr before the word
/// was opened: the fallback only ever clicks and types into Herdr.
final class HerdrClickTap {
  private static let linkHandledFile = NSHomeDirectory() + "/.cache/herdr-link-handled"
  private static let cmdClickFile = NSHomeDirectory() + "/.cache/herdr-cmd-click"
  private static let linkWaitSeconds = 1.0
  private static let checkSeconds = 0.1
  private static let shiftKey: CGKeyCode = 56

  private let log: (String, String) -> Void
  private var tap: CFMachPort?
  private var cmdClicked = false
  private var clickedAt = Date.distantPast
  private var fallback: Timer?

  init(log: @escaping (String, String) -> Void) {
    self.log = log
  }

  /// Listens to the clicks while `active`.
  func setActive(_ active: Bool) {
    if active {
      start()
    } else {
      cmdClicked = false
      fallback?.invalidate()
      fallback = nil
      if let tap {
        CGEvent.tapEnable(tap: tap, enable: false)
      }
    }
  }

  private func start() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: true)
      return
    }
    let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, info in
      let owner = Unmanaged<HerdrClickTap>.fromOpaque(info!).takeUnretainedValue()
      owner.handle(type: type, event: event)
      return Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: CGEventMask(mask), callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else {
      log("Could not tap the clicks, is Accessibility granted?", "warning")
      return
    }
    self.tap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }

  private func handle(type: CGEventType, event: CGEvent) {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      if let tap {
        CGEvent.tapEnable(tap: tap, enable: true)
      }
    case .leftMouseDown:
      let flags = event.flags
      cmdClicked =
        HerdrFinder.isCmdClick(
          cmd: flags.contains(.maskCommand), alt: flags.contains(.maskAlternate), shift: flags.contains(.maskShift),
          ctrl: flags.contains(.maskControl), fn: flags.contains(.maskSecondaryFn))
        && isHerdrWindow(at: event.location)
      if cmdClicked {
        clickedAt = Date()
      }
    case .leftMouseUp:
      guard cmdClicked else {
        return
      }
      cmdClicked = false
      watch(event.location)
    default:
      break
    }
  }

  /// Checks the click until `link.js` marks it handled, another app comes over it, or the wait is over.
  private func watch(_ point: CGPoint) {
    fallback?.invalidate()
    let started = Date()
    let timer = Timer(timeInterval: Self.checkSeconds, repeats: true) { [weak self] timer in
      guard let self else {
        timer.invalidate()
        return
      }
      let step = HerdrFinder.cmdClickStep(
        handled: self.linkHandled(), herdrUnderClick: self.isHerdrWindow(at: point),
        elapsed: Date().timeIntervalSince(started), wait: Self.linkWaitSeconds)
      switch step {
      case .wait:
        return
      case .handled:
        self.log("Cmd-click handled by jm-open-file's link.js", "info")
      case .skip:
        self.log("Cmd-click left alone: another app is now in front of Herdr", "info")
      case .open:
        self.log("Cmd-click on what Herdr does not see as a link: opening the word under the pointer", "info")
        self.openAt(point)
      }
      timer.invalidate()
      self.fallback = nil
    }
    fallback = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  /// Whether `link.js` touched its file since the cmd-click.
  private func linkHandled() -> Bool {
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: Self.linkHandledFile),
      let modified = attributes[.modificationDate] as? Date
    else {
      return false
    }
    return modified >= clickedAt
  }

  /// Whether Herdr is the frontmost app and owns the frontmost window at `point`.
  private func isHerdrWindow(at point: CGPoint) -> Bool {
    guard let front = NSWorkspace.shared.frontmostApplication, front.localizedName == HerdrModule.appName,
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
    else {
      return false
    }
    return HerdrFinder.windowOwner(at: point, in: windows) == front.processIdentifier
  }

  /// Opens the word at the point with the `jm-open-file` mod, which reads it and its line.
  private func openAt(_ point: CGPoint) {
    guard FileManager.default.createFile(atPath: Self.cmdClickFile, contents: Data()) else {
      log("Cannot write \(Self.cmdClickFile)", "error")
      return
    }
    doubleClick(at: point)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
      if let code = KeyCodes.code(for: "o") {
        KeyPoster.press(CGKeyCode(code), flags: .maskCommand)
      }
    }
  }

  /// Shift-double-clicks at the point, which selects the word and focuses its pane. Shift bypasses mouse reporting of
  /// programs like Copilot CLI or pagers; Herdr reads the live modifier state, so shift is pressed, not just flagged.
  private func doubleClick(at point: CGPoint) {
    postShift(down: true)
    for count in 1...2 {
      for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = .maskShift
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        event?.post(tap: .cghidEventTap)
      }
    }
    postShift(down: false)
  }

  private func postShift(down: Bool) {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: Self.shiftKey, keyDown: down)
    event?.flags = down ? .maskShift : []
    event?.post(tap: .cghidEventTap)
  }
}
