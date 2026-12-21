import AppKit
import ApplicationServices
import NailgunKit

/// Reports each window getting the focus, in any app: a window focused in its app, or the focused window of an app
/// being activated. Its Accessibility observers run on a thread of their own, so a slow app never blocks the main one.
final class FocusedWindowWatcher: NSObject {
  private let onFocus: (UInt32) -> Void
  /// The observers by app, only touched on `thread`.
  private var observers: [pid_t: AXObserver] = [:]
  private var thread: Thread?

  /// Calls `onFocus` on the main queue with the ID of each window getting the focus.
  init(onFocus: @escaping (UInt32) -> Void) {
    self.onFocus = onFocus
    super.init()
    let ready = DispatchSemaphore(value: 0)
    let thread = Thread {
      RunLoop.current.add(Port(), forMode: .default)
      ready.signal()
      RunLoop.current.run()
    }
    thread.name = "nailgun.focusedWindowWatcher"
    thread.qualityOfService = .userInitiated
    thread.start()
    ready.wait()
    self.thread = thread
  }

  /// Watches the app with `pid`, and reports its focused window, e.g. once it is activated.
  func activated(_ pid: pid_t) {
    run(#selector(attachAndReport(_:)), pid)
  }

  /// Watches the app with `pid`, e.g. once it is launched.
  func watch(_ pid: pid_t) {
    run(#selector(attach(_:)), pid)
  }

  /// Stops watching the app with `pid`, e.g. once it quit.
  func forget(_ pid: pid_t) {
    run(#selector(detach(_:)), pid)
  }

  private func run(_ selector: Selector, _ pid: pid_t) {
    guard let thread else {
      return
    }
    perform(selector, on: thread, with: NSNumber(value: pid), waitUntilDone: false)
  }

  @objc private func attachAndReport(_ pid: NSNumber) {
    attach(pid)
    let app = AXUIElementCreateApplication(pid.int32Value)
    AXUIElementSetMessagingTimeout(app, 1)
    if let window: AXUIElement = Accessibility.value(app, kAXFocusedWindowAttribute) {
      report(Window(element: window, pid: pid.int32Value).id)
    }
  }

  @objc private func attach(_ pid: NSNumber) {
    let pid = pid.int32Value
    guard observers[pid] == nil else {
      return
    }
    let callback: AXObserverCallback = { _, element, _, refcon in
      guard let refcon else {
        return
      }
      let watcher = Unmanaged<FocusedWindowWatcher>.fromOpaque(refcon).takeUnretainedValue()
      var pid: pid_t = 0
      AXUIElementGetPid(element, &pid)
      watcher.report(Window(element: element, pid: pid).id)
    }
    var created: AXObserver?
    guard AXObserverCreate(pid, callback, &created) == .success, let created else {
      return
    }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    let added = AXObserverAddNotification(
      created, app, kAXFocusedWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    guard added == .success else {
      return
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(created), .defaultMode)
    observers[pid] = created
  }

  @objc private func detach(_ pid: NSNumber) {
    guard let observer = observers.removeValue(forKey: pid.int32Value) else {
      return
    }
    CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
  }

  private func report(_ id: UInt32) {
    guard id != 0 else {
      return
    }
    DispatchQueue.main.async { [weak self] in
      self?.onFocus(id)
    }
  }
}
