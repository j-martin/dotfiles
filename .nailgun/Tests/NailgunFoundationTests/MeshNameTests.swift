import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshNameTests {
  @Test func namesAMachineAfterItsDestinationWhenItsNameIsTaken() {
    #expect(MeshSettings.uniqueName(for: "root@a.pve.example.com", taken: ["a"]) == "a-pve")
    #expect(MeshSettings.uniqueName(for: "root@a.pve.example.com", taken: []) == "a")
    #expect(MeshSettings.uniqueName(for: "b.example.com:2222", taken: ["b", "b-example", "b-example-com"]) == "b-2")
    #expect(MeshSettings.uniqueName(for: "10.0.0.5", taken: []) == "10-0-0-5")
  }

  @Test func keptNameIsReplacedBySetDefaultName() throws {
    let path = NSTemporaryDirectory() + "mesh-name-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    _ = MeshSettings.defaultName(storePath: path)
    try MeshSettings.setDefaultName("a-pve", storePath: path)
    #expect(MeshSettings.defaultName(storePath: path) == "a-pve")
  }

  @Test func tellsAnotherMachineByItsHostKeys() {
    #expect(MeshPair.differs(known: ["ssh-ed25519 OLD"], told: ["ssh-ed25519 NEW root@a"]))
    #expect(!MeshPair.differs(known: ["ssh-ed25519 NEW"], told: ["ssh-ed25519 NEW root@a"]))
    #expect(!MeshPair.differs(known: [], told: ["ssh-ed25519 NEW"]))
  }
}
