import AppKit

/// Receives the URLs opened with Nailgun.app, the default browser once chosen in System Settings, and routes them with
/// `LinkRouter`.
final class URLEvents: NSObject {
  static let shared = URLEvents()

  /// Starts receiving `kAEGetURL` Apple Events.
  func start() {
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(handle(_:reply:)), forEventClass: AEEventClass(kInternetEventClass),
      andEventID: AEEventID(kAEGetURL))
  }

  @objc private func handle(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else {
      return
    }
    LinkRouter.handle(url)
  }
}
