import Foundation
import NailgunFoundation
import Testing

struct MeshPresenceTests {
  private let start = Date(timeIntervalSince1970: 1000)

  @Test func theMachinesThereAtFirstTellNothing() {
    var presence = MeshPresence()
    #expect(presence.update(["mini", "box"], at: start).isEmpty)
    #expect(presence.update(["mini", "box"], at: start + 5).isEmpty)
  }

  @Test func tellsAMachineJoining() {
    var presence = MeshPresence()
    _ = presence.update(["mini"], at: start)
    #expect(presence.update(["mini", "ipad"], at: start + 5) == [.joined("ipad")])
  }

  @Test func tellsAMachineLeavingOnceOutOfReachForTheGrace() {
    var presence = MeshPresence(graceSeconds: 20)
    _ = presence.update(["mini"], at: start)
    #expect(presence.update([], at: start + 5).isEmpty)
    #expect(presence.update([], at: start + 15).isEmpty)
    #expect(presence.update([], at: start + 25) == [.left("mini")])
    #expect(presence.update([], at: start + 30).isEmpty)
    #expect(presence.update(["mini"], at: start + 35) == [.joined("mini")])
  }

  @Test func aBlipTellsNothing() {
    var presence = MeshPresence(graceSeconds: 20)
    _ = presence.update(["mini"], at: start)
    #expect(presence.update([], at: start + 5).isEmpty)
    #expect(presence.update(["mini"], at: start + 10).isEmpty)
    #expect(presence.update([], at: start + 15).isEmpty)
    #expect(presence.update([], at: start + 30).isEmpty)
  }
}
