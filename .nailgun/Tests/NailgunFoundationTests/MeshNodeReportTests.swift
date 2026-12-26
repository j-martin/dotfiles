import Foundation
import MeshCore
import Testing

@testable import NailgunFoundation

@Suite struct MeshNodeReportTests {
  @Test func gathersEachMachineUpOrDownWithWhatIsKnownOfIt() throws {
    let status = MeshStatus(
      name: "mac", links: ["pi"], machines: ["mac": ["pi"], "pi": ["mac"]],
      down: ["box.local": "not paired"])
    let report = MeshNodeReport(
      status: status,
      hosts: [
        MeshSettings.Host(name: "pi", destination: "pi", alternatives: ["pi.tail"]),
        MeshSettings.Host(name: "box", destination: "box.local"),
      ],
      learned: ["pi": ["pi.local"]], events: ["pi": ["home.sync", "audio.devices"]],
      builds: ["pi": MeshBinaries.Platform(pending: false, os: "linux", arch: "aarch64", commit: "abc", glibc: "2.35")])

    #expect(report.nodes.keys.sorted() == ["box", "mac", "pi"])
    #expect(report.nodes["mac"]?.here == true)
    let pi = try #require(report.nodes["pi"])
    #expect(pi.state == "up")
    #expect(pi.destinations == ["pi", "pi.tail"])
    #expect(pi.addresses == ["pi.local"])
    #expect(pi.events == ["audio.devices", "home.sync"])
    #expect(pi.commit == "abc")
    #expect(pi.glibc == "2.35")
    #expect(report.nodes["box"]?.state == "down")
    #expect(report.nodes["box"]?.reason == "not paired")
    #expect(try report.yaml().hasPrefix("name: mac\nnodes:\n"))
  }
}
