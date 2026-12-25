import Foundation
import MeshCore
import Testing

@testable import NailgunFoundation

struct MeshSSHConfigTests {
  private func reply(from machine: String, _ tunnels: [SSHTunnel]) -> MeshMessage {
    let arguments = tunnels.map { String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) }
    return MeshMessage(kind: .reply, from: machine, arguments: arguments)
  }

  @Test func routesEachMachineThroughItsOpenTunnelOnAnotherMachine() {
    let replies = [
      reply(
        from: "pi",
        [
          SSHTunnel(host: "nas", port: 2223, mesh: true, failure: "taken", machine: "nas"),
          SSHTunnel(host: "box", port: 2224, mesh: true, machine: "box", user: "jm", hostKey: "ssh-ed25519 P"),
        ]),
      reply(from: "mac", []),
    ]
    #expect(
      MeshStatus.routes(from: replies)
        == ["pi": MeshRoute(hub: "box", port: 2224, user: "jm", hostKey: "ssh-ed25519 P")])
  }

  @Test func reachesAMachineThroughTheHubItsTunnelOpensOn() {
    let direct = ["box": MeshSSHConfig.Direct(hostName: "box.local", identityFile: "~/.ssh/mesh-box")]
    let routes = [
      "pi": MeshRoute(hub: "box", port: 2224, user: "jm", hostKey: "ssh-ed25519 P"),
      "nas": MeshRoute(hub: "pi", port: 2225),
      "lost": MeshRoute(hub: "nowhere", port: 2226),
    ]
    let (config, knownHosts) = MeshSSHConfig.text(here: "mac", direct: direct, routes: routes)
    #expect(config.contains("Host box.mesh\n  HostName box.local\n  Port 22\n  IdentityFile ~/.ssh/mesh-box"))
    #expect(config.contains("Host pi.mesh\n  HostName 127.0.0.1\n  Port 2224\n  User jm\n  HostKeyAlias pi.mesh"))
    #expect(config.contains("ProxyJump box.mesh"))
    #expect(config.contains("Host nas.mesh") && config.contains("ProxyJump pi.mesh"))
    #expect(!config.contains("lost.mesh"))
    #expect(knownHosts == "pi.mesh ssh-ed25519 P\n")
    #expect(MeshSSHConfig.machines(in: config) == ["box", "nas", "pi"])
  }

  @Test func prefersTheTunnelOpenHereWithoutAJump() {
    let direct = ["pi": MeshSSHConfig.Direct(hostName: "pi.local", identityFile: "~/.ssh/mesh-pi")]
    let (config, _) = MeshSSHConfig.text(
      here: "mac", direct: direct, routes: ["pi": MeshRoute(hub: "mac", port: 2222)])
    #expect(config.contains("Host pi.mesh\n  HostName 127.0.0.1\n  Port 2222"))
    #expect(!config.contains("ProxyJump") && !config.contains("pi.local"))
  }

  @Test func includesItselfFirstInTheSSHConfigOnce() {
    let included = MeshSSHConfig.including("Host github.com\n  User git\n")
    #expect(included?.hasPrefix("Include ~/.local/share/nailgun/mesh-ssh-config\n\nHost github.com") == true)
    #expect(MeshSSHConfig.including(included ?? "") == nil)
  }

  @Test func rsyncReachesTheMachinesOfTheMeshThroughTheirAlias() {
    #expect(
      MeshCLI.meshPaths(["-av", "pi:~/notes/", "./notes/", "github.com:x", "-e", "ssh"], machines: ["pi"])
        == ["-av", "pi.mesh:~/notes/", "./notes/", "github.com:x", "-e", "ssh"])
  }

  @Test func labelsTheEventsTakingAValueEachMachineListsPerMachine() {
    let run = MeshEventInfo(
      event: "jobs.run", summary: "s", arguments: [.init(name: "n", summary: "", listedBy: "jobs.list")])
    #expect(MeshCLI.scope(run) == "per machine")
    #expect(MeshCLI.scope(MeshEventInfo(event: "media.next", summary: "s")) == "global")
    #expect(TextTable.lines(header: ["A", "B"], [["long", "x"]]) == ["A     B", "long  x"])
  }

  @Test func addsAPairedHostToTheMeshHostsKeepingTheRest() {
    let text = "# mine\nmesh:\n  hosts:\n    - name: pi\n      destination: pi\nother: 1\n"
    let added = SpacesSettingsFile.append(to: "hosts", under: "mesh", in: text) {
      MeshCLI.hostLines(name: "nas", destination: "nas", options: ["-p", "2200"], indent: $0)
    }
    #expect(
      added
        == "# mine\nmesh:\n  hosts:\n    - name: pi\n      destination: pi\n    - name: nas\n      destination: nas\n"
        + "      options: [\"-p\", \"2200\"]\nother: 1\n")
    let fresh = SpacesSettingsFile.append(to: "hosts", under: "mesh", in: "other: 1\n") {
      MeshCLI.hostLines(name: "nas", destination: "nas", options: [], indent: $0)
    }
    #expect(fresh == "other: 1\nmesh:\n  hosts:\n    - name: nas\n      destination: nas\n")
  }
}
