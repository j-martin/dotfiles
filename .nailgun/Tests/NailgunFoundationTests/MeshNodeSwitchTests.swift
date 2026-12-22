import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshNodeSwitchTests {
  private func storePath() -> String {
    return FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())-nailgun.sqlite").path
  }

  @Test func runsByDefault() {
    #expect(!MeshNodeSwitch(storePath: storePath()).isStopped)
  }

  @Test func staysStoppedUntilStarted() throws {
    let path = storePath()
    try MeshNodeSwitch(storePath: path).set(stopped: true)
    #expect(MeshNodeSwitch(storePath: path).isStopped)
    try MeshNodeSwitch(storePath: path).set(stopped: false)
    #expect(!MeshNodeSwitch(storePath: path).isStopped)
  }
}
