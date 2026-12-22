import Foundation
import MeshCore
import Testing

struct MediaMeshTests {
  @Test func resumesTheMachineThatPausedLast() {
    let paused = [
      MediaMesh.Paused(machine: "mac", pausedAt: Date(timeIntervalSince1970: 10), musicOnly: false),
      MediaMesh.Paused(machine: "ipad", pausedAt: Date(timeIntervalSince1970: 20), musicOnly: false),
    ]
    #expect(MediaMesh.choose(paused) == "ipad")
  }

  @Test func musicLosesToAnyOtherPlayer() {
    let paused = [
      MediaMesh.Paused(machine: "mac", pausedAt: Date(timeIntervalSince1970: 10), musicOnly: false),
      MediaMesh.Paused(machine: "mini", pausedAt: Date(timeIntervalSince1970: 20), musicOnly: true),
    ]
    #expect(MediaMesh.choose(paused) == "mac")
  }

  @Test func resumesMusicWhenNothingElsePaused() {
    let paused = [MediaMesh.Paused(machine: "mini", pausedAt: Date(timeIntervalSince1970: 20), musicOnly: true)]
    #expect(MediaMesh.choose(paused) == "mini")
    #expect(MediaMesh.choose([]) == nil)
  }

  @Test func readsTheReplyItWrites() {
    let reply = MediaMesh.reply(pausedAt: Date(timeIntervalSince1970: 42), musicOnly: true)
    #expect(
      MediaMesh.paused(by: "mac", reply: reply)
        == MediaMesh.Paused(machine: "mac", pausedAt: Date(timeIntervalSince1970: 42), musicOnly: true))
    #expect(MediaMesh.paused(by: "mac", reply: []) == nil)
    #expect(MediaMesh.paused(by: "mac", reply: ["x", "music"]) == nil)
  }

  @Test func aToggleTellsWhatItPausedElseResumes() {
    #expect(MediaMesh.pausedSummary(0) == nil)
    #expect(MediaMesh.pausedSummary(1) == "Paused on 1 machine")
    #expect(MediaMesh.pausedSummary(3) == "Paused on 3 machines")
    #expect(MediaMesh.resumedSummary("mac") == "Resumed on mac")
    #expect(MediaMesh.resumedSummary(nil) == "Nothing to pause or resume")
  }
}
