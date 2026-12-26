import Foundation
import Testing
import Yams

@testable import NailgunFoundation

@Suite struct MeshAddressesTests {
  @Test func triesTheAddressesAMachineToldAfterItsHostsOwn() {
    let host = MeshSettings.Host(name: "pi", destination: "pi", alternatives: ["pi.tail"])
    #expect(
      MeshAddresses.addresses(of: host, learned: ["pi": ["pi.tail", "192.168.1.5"]])
        == ["pi", "pi.tail", "192.168.1.5"])
    #expect(MeshAddresses.addresses(of: host, learned: [:]) == ["pi", "pi.tail"])
  }

  @Test func tellsTheAddressesOfTheSettingFirst() {
    let own = MeshAddresses.own(MeshSettings(addresses: ["home.example.com"]))
    #expect(own.first == "home.example.com")
    #expect(own.count > 1)
  }

  @Test func keepsWhatTheMachinesTold() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    #expect(MeshAddresses.learn("pi", ["pi.local"], storePath: path))
    #expect(!MeshAddresses.learn("pi", ["pi.local"], storePath: path))
    #expect(MeshAddresses.learned(storePath: path) == ["pi": ["pi.local"]])
  }

  @Test func readsTheAddressesSetting() throws {
    let settings = try YAMLDecoder().decode(MeshSettings.self, from: "name: a\naddresses: [a.example.com]\n")
    #expect(settings.addresses == ["a.example.com"])
  }

  @Test func leavesOutTheInterfacesOfContainersAndVirtualMachines() {
    #expect(MeshPairQR.isVirtual("docker0"))
    #expect(MeshPairQR.isVirtual("br-1a2b3c"))
    #expect(MeshPairQR.isVirtual("bridge100"))
    #expect(!MeshPairQR.isVirtual("en0"))
    #expect(!MeshPairQR.isVirtual("eth0"))
    #expect(!MeshPairQR.isVirtual("tailscale0"))
  }
}
