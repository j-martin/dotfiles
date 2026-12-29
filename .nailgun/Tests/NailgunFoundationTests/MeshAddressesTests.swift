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

  @Test func keepsWhatAMachineToldBeforeAfterWhatItTellsNow() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    MeshAddresses.learn("pi", ["pi.local", "10.0.0.2"], storePath: path)
    #expect(MeshAddresses.learn("pi", ["pi.ts.net", "10.0.0.2"], storePath: path))
    #expect(MeshAddresses.learned(storePath: path) == ["pi": ["pi.ts.net", "10.0.0.2", "pi.local"]])
  }

  @Test func keepsAtMostSoManyAddresses() {
    let told = (0..<20).map { "10.0.0.\($0)" }
    #expect(MeshAddresses.merge(told, after: ["pi.local"]).count == MeshAddresses.maxKept)
  }

  @Test func triesTheQuickestAddressAnsweringNext() {
    let addresses = ["box.local", "box.ts.net", "10.0.0.2"]
    #expect(MeshAddresses.next(after: 0, in: addresses, answering: ["10.0.0.2", "box.ts.net"]) == 2)
    #expect(MeshAddresses.next(after: 2, in: addresses, answering: ["10.0.0.2", "box.ts.net"]) == 1)
  }

  @Test func triesTheNextAddressWhenNoneAnswered() {
    #expect(MeshAddresses.next(after: 2, in: ["a", "b", "c"], answering: []) == 0)
  }

  @Test func readsTheSSHPortOfAHost() {
    #expect(MeshSettings.Host(name: "a").sshPort == 22)
    #expect(MeshSettings.Host(name: "a", options: ["-p", "2200"]).sshPort == 2200)
    #expect(MeshSettings.Host(name: "a", options: ["-oPort=2201"]).sshPort == 2201)
  }

  @Test func keepsTheNameAMachineHadFirst() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    let store = try NailgunStore(path: path)
    try store.write(MeshSettings.nameDocument, "mac")
    #expect(MeshSettings.defaultName(storePath: path) == "mac")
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
