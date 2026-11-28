import Foundation

/// A Wi-Fi network of the private setting `networks`.
public struct WifiNetwork: Decodable, Equatable, Sendable {
  public var ssid: String
  public var cidrs: [String]?
  /// Whether Tailscale is up on this network.
  public var tailscale: Bool

  public init(ssid: String, cidrs: [String]? = nil, tailscale: Bool) {
    self.ssid = ssid
    self.cidrs = cidrs
    self.tailscale = tailscale
  }
}

/// What to run for the current network.
public struct TailscaleDecision: Equatable, Sendable {
  /// `up` or `down`.
  public var command: String
  /// Identifies the decision, so each one runs once per change.
  public var state: String
  public var message: String
}

/// Turns Tailscale on or off when joining a Wi-Fi network listed in `networks` and the interface has an address in one
/// of its CIDRs. Any other network, including no Wi-Fi network, runs `tailscale up`.
public enum TailscalePolicy {
  /// Returns the decision for `ssid` and the IPv4 `addresses` of the Wi-Fi interface.
  public static func decide(ssid: String?, addresses: [String], networks: [WifiNetwork]) -> TailscaleDecision {
    guard let ssid else {
      return TailscaleDecision(command: "up", state: "up", message: "no Wi-Fi network")
    }
    for network in networks where network.ssid == ssid {
      guard let (cidr, ip) = Cidr.anyContains(network.cidrs ?? [], addresses) else {
        continue
      }
      let message = "on \(ssid) with \(ip) in \(cidr)"
      if network.tailscale {
        return TailscaleDecision(command: "up", state: "up", message: message)
      }
      return TailscaleDecision(command: "down", state: "down \(ssid) \(ip)", message: message)
    }
    return TailscaleDecision(command: "up", state: "up", message: "on \(ssid)")
  }
}
