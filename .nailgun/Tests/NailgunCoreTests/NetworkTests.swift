import Foundation
import Testing

@testable import NailgunCore

@Suite struct NetworkTests {
  @Test func containsMatchesThePrefix() {
    #expect(Cidr.contains("192.168.1.0/24", "192.168.1.42"))
    #expect(!Cidr.contains("192.168.1.0/24", "192.168.2.42"))
    #expect(Cidr.contains("10.0.0.0/8", "10.255.1.1"))
    #expect(Cidr.contains("172.16.0.0/12", "172.31.255.255"))
    #expect(!Cidr.contains("172.16.0.0/12", "172.32.0.0"))
  }

  @Test func containsEdges() {
    #expect(Cidr.contains("0.0.0.0/0", "8.8.8.8"))
    #expect(Cidr.contains("192.168.1.5", "192.168.1.5"))
    #expect(!Cidr.contains("192.168.1.5", "192.168.1.6"))
    #expect(Cidr.contains("192.168.1.5/32", "192.168.1.5"))
  }

  @Test func containsRejectsInvalid() {
    #expect(!Cidr.contains("192.168.1.0/33", "192.168.1.1"))
    #expect(!Cidr.contains("192.168.1.0/24", "192.168.1.256"))
    #expect(!Cidr.contains("192.168.1.0/24", "fe80::1"))
    #expect(!Cidr.contains("nope", "192.168.1.1"))
  }

  @Test func anyContainsReturnsTheMatch() {
    let match = Cidr.anyContains(["10.0.0.0/8", "192.168.1.0/24"], ["172.17.0.1", "192.168.1.9"])
    #expect(match?.cidr == "192.168.1.0/24")
    #expect(match?.ip == "192.168.1.9")
    #expect(Cidr.anyContains(["10.0.0.0/8"], ["192.168.1.9"]) == nil)
  }

  private let office = WifiNetwork(ssid: "Office", cidrs: ["192.168.1.0/24"], tailscale: false)

  @Test func turnsTailscaleDownOnAKnownNetworkWithAMatchingAddress() {
    let decision = TailscalePolicy.decide(ssid: "Office", addresses: ["192.168.1.9"], networks: [office])
    #expect(decision.command == "down")
    #expect(decision.state == "down Office 192.168.1.9")
    #expect(decision.message == "on Office with 192.168.1.9 in 192.168.1.0/24")
  }

  @Test func keepsTailscaleUpWhenTheNetworkSaysSo() {
    let network = WifiNetwork(ssid: "Office", cidrs: ["192.168.1.0/24"], tailscale: true)
    let decision = TailscalePolicy.decide(ssid: "Office", addresses: ["192.168.1.9"], networks: [network])
    #expect(decision.command == "up")
    #expect(decision.state == "up")
  }

  @Test func turnsTailscaleUpWhenTheAddressIsOutsideTheCidrs() {
    let decision = TailscalePolicy.decide(ssid: "Office", addresses: ["10.1.1.1"], networks: [office])
    #expect(decision == TailscaleDecision(command: "up", state: "up", message: "on Office"))
  }

  @Test func turnsTailscaleUpWithoutAWifiNetwork() {
    let decision = TailscalePolicy.decide(ssid: nil, addresses: [], networks: [office])
    #expect(decision == TailscaleDecision(command: "up", state: "up", message: "no Wi-Fi network"))
  }
}
