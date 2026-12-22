import UIKit
import WatchConnectivity

/// Answers the watch app: its play/pause links the mesh for a moment when the app is in the background, woken by the
/// message, then toggles the media of every machine and replies what it did.
@MainActor
final class WatchRelay: NSObject, WCSessionDelegate {
  /// How long a toggle waits for the hosts to link.
  private static let linkSeconds = 6.0
  private let client: MeshClient

  init(client: MeshClient) {
    self.client = client
    super.init()
  }

  /// Starts listening to the watch, when the device pairs with one.
  func activate() {
    guard WCSession.isSupported() else {
      return
    }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
  ) {}

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

  /// Activates again for the next watch, e.g. once the user switched watches.
  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  nonisolated func session(
    _ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void
  ) {
    let action = message[WatchMessage.actionKey] as? String
    let reply = Reply(replyHandler)
    Task { @MainActor in await self.handle(action, reply: reply) }
  }

  private func handle(_ action: String?, reply: Reply) async {
    guard action == WatchMessage.playPause else {
      reply.send("Unknown request: \(action ?? "none")")
      return
    }
    let application = UIApplication.shared
    let task = application.beginBackgroundTask(withName: "Watch play/pause")
    let background = application.applicationState != .active
    if background {
      client.start()
    }
    let text =
      await client.waitUntilLinked(within: Self.linkSeconds)
      ? await client.togglePlayback() : "No machine of the mesh reachable"
    reply.send(text)
    if application.applicationState != .active {
      client.stop()
    }
    application.endBackgroundTask(task)
  }

  /// The watch's reply handler, called once on the main actor.
  private final class Reply: @unchecked Sendable {
    private let handler: ([String: Any]) -> Void

    init(_ handler: @escaping ([String: Any]) -> Void) {
      self.handler = handler
    }

    func send(_ text: String) {
      handler([WatchMessage.resultKey: text])
    }
  }
}
