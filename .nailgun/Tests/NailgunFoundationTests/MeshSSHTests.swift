import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshSSHTests {
  @Test func aTunnelIsReachedOnTheLoopbackWithTheHostKeyTrustedForLocalhost() {
    let target = MeshSSH.tunnel("mac", reaching: "jm@localhost:2222")
    #expect(target.arguments == ["-p", "2222", "-o", "HostKeyAlias=[localhost]:2222", "jm@127.0.0.1"])
    #expect(target.label == "mac  (jm@127.0.0.1:2222)")
    #expect(MeshSSH.tunnel("box", reaching: "box").arguments == ["box"])
  }

  @Test func aMachineWithATunnelHereIsReachedThroughItRatherThanItsDestination() {
    let hosts = [
      MeshSettings.Host(name: "box", destination: "box.local"),
      MeshSettings.Host(name: "pi", destination: "pi.local"),
    ]
    let targets = MeshSSH.targets(hosts: hosts, reach: ["box": "jm@localhost:2222", "mac": "jm@localhost:2223"])
    #expect(targets.map(\.machine) == ["box", "mac", "pi"])
    #expect(targets[0].address == "jm@127.0.0.1:2222")
    #expect(targets[1].address == "jm@127.0.0.1:2223")
    #expect(targets[2].arguments.last == "pi.local")
    #expect(targets[2].arguments.contains("IdentitiesOnly=yes"))
  }
}
