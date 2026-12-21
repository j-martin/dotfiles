import ApplicationServices
import Foundation
import NailgunKit

/// Calls back when a Slack window is created or its title changes,
/// e.g. on opening the To-dos tab.
final class SlackTitleWatcher {
  private let onChange: () -> Void
  private var observer: AXObserver?
  private var source: CFRunLoopSource?

  /// Watches Slack while it runs, following its launches and terminations through `appEvents`.
  init(appEvents: AppEvents, onChange: @escaping () -> Void) {
    self.onChange = onChange
    appEvents.subscribe { [weak self] event, app in
      guard app.bundleIdentifier == SlackAccessibility.bundleID else {
        return
      }
      switch event {
      case .launched:
        self?.attach(pid: app.processIdentifier)
      case .terminated:
        self?.detach()
      default:
        break
      }
    }
    if let app = SlackAccessibility.app {
      attach(pid: app.processIdentifier)
    }
  }

  deinit {
    detach()
  }

  private func attach(pid: pid_t) {
    detach()
    let callback: AXObserverCallback = { _, element, notification, refcon in
      guard let refcon else {
        return
      }
      Unmanaged<SlackTitleWatcher>.fromOpaque(refcon).takeUnretainedValue().handle(
        element: element, notification: notification as String)
    }
    var created: AXObserver?
    guard AXObserverCreate(pid, callback, &created) == .success, let created else {
      return
    }
    observer = created
    let reference = Unmanaged.passUnretained(self).toOpaque()
    AXObserverAddNotification(
      created, AXUIElementCreateApplication(pid), kAXWindowCreatedNotification as CFString, reference)
    for window in SlackAccessibility.windows(pid: pid) {
      AXObserverAddNotification(created, window, kAXTitleChangedNotification as CFString, reference)
    }
    source = AXObserverGetRunLoopSource(created)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
  }

  private func detach() {
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }
    source = nil
    observer = nil
  }

  private func handle(element: AXUIElement, notification: String) {
    if notification == kAXWindowCreatedNotification, let observer {
      AXObserverAddNotification(
        observer, element, kAXTitleChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    }
    onChange()
  }
}
