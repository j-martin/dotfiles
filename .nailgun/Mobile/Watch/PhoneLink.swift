import Foundation
import Observation
import WatchConnectivity

/// The watch's link to the iPhone app, which acts on the mesh for it (`WatchRelay`).
@MainActor
@Observable
final class PhoneLink: NSObject, WCSessionDelegate {
  /// What the last request did, nil before the first one.
  private(set) var result: String?
  private(set) var waiting = false

  override init() {
    super.init()
    if WCSession.isSupported() {
      WCSession.default.delegate = self
      WCSession.default.activate()
    }
  }

  /// Asks the iPhone to pause every machine's media.
  func pause() {
    ask(WatchMessage.pause)
  }

  /// Asks the iPhone to resume the media on the machine that paused last.
  func play() {
    ask(WatchMessage.play)
  }

  /// Asks the iPhone to lock every Mac of the mesh.
  func lockAll() {
    ask(WatchMessage.lockAll)
  }

  /// Sends `action` to the iPhone, showing its reply.
  private func ask(_ action: String) {
    let session = WCSession.default
    guard session.activationState == .activated else {
      result = "Not connected to the iPhone yet"
      return
    }
    guard session.isReachable else {
      result = "The iPhone is not reachable"
      return
    }
    waiting = true
    // WatchConnectivity calls them on a queue of its own: `@Sendable` keeps them off the main actor, whose isolation
    // check would otherwise stop the app there.
    session.sendMessage(
      [WatchMessage.actionKey: action],
      replyHandler: { @Sendable reply in
        let text = reply[WatchMessage.resultKey] as? String ?? "Done"
        Task { @MainActor in self.finish(text) }
      },
      errorHandler: { @Sendable error in
        let text = error.localizedDescription
        Task { @MainActor in self.finish(text) }
      })
  }

  private func finish(_ text: String) {
    waiting = false
    result = text
  }

  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
  ) {}
}
