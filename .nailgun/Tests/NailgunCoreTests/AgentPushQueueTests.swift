import Foundation
import Testing

@testable import NailgunCore

@Suite struct AgentPushQueueTests {
  private func blocked(_ terminal: String, at seconds: Double) -> HerdrNotification {
    return HerdrNotification(
      date: Date(timeIntervalSince1970: seconds), status: "blocked", terminal: terminal, title: terminal,
      directory: "~")
  }

  @Test func pushesOnlyTheAgentsStillBlockedOnce() {
    var queue = AgentPushQueue()
    queue.add(blocked("t2", at: 2))
    queue.add(blocked("t1", at: 1))
    queue.add(blocked("t3", at: 3))
    #expect(queue.due(blocked: ["t1", "t2"]).map(\.terminal) == ["t1", "t2"])
    #expect(queue.due(blocked: ["t1", "t2"]).isEmpty)
  }

  @Test func keepsNoDoneAgent() {
    var queue = AgentPushQueue()
    var done = blocked("t1", at: 1)
    done.status = "done"
    queue.add(done)
    #expect(queue.due(blocked: ["t1"]).isEmpty)
  }
}
