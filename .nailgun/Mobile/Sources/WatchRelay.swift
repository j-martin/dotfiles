import UIKit
import WatchConnectivity

/// Answers the watch app: its pause, play and lock buttons link the mesh for a moment when the app is in the
/// background, woken by the message, then pause every machine, resume on the one that paused last or lock every Mac,
/// and reply what they did.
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
    guard let action, [WatchMessage.pause, WatchMessage.play, WatchMessage.lockAll].contains(action) else {
      reply.send("Unknown request: \(action ?? "none")")
      return
    }
    let text = await client.whileLinked("Watch \(action)", within: Self.linkSeconds) {
      switch action {
      case WatchMessage.lockAll:
        return self.client.lockEverywhere()
      case WatchMessage.pause:
        return await self.client.pauseSummary()
      default:
        return await self.client.resumeSummary()
      }
    }
    reply.send(text)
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
