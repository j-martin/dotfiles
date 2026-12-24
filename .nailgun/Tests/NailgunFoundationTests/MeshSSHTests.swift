import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshSSHTests {
  @Test func aTunnelTargetBecomesAPortAndADestination() {
    #expect(MeshSSH.arguments(reaching: "jm@localhost:2222") == ["-p", "2222", "jm@localhost"])
    #expect(MeshSSH.arguments(reaching: "box") == ["box"])
  }

  @Test func aHostOfTheSettingIsReachedThroughItsDestinationRatherThanItsTunnel() {
    let host = MeshSettings.Host(name: "box", destination: "box.local")
    let targets = MeshSSH.targets(
      hosts: [host], reach: ["box": "jm@localhost:2222", "mac": "jm@localhost:2223"])
    #expect(targets.map(\.machine) == ["box", "mac"])
    #expect(targets[0].arguments.last == "box.local")
    #expect(targets[0].arguments.contains("IdentitiesOnly=yes"))
    #expect(targets[1].arguments == ["-p", "2223", "jm@localhost"])
    #expect(targets[1].label == "mac  (jm@localhost)")
  }
}
