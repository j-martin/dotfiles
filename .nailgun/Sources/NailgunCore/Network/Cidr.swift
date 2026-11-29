import Foundation

/// IPv4 CIDR matching, e.g. `Cidr.contains("192.168.1.0/24", "192.168.1.42")`.
public enum Cidr {
  /// Returns the IPv4 address as an integer, or nil when it is not a valid address.
  public static func toInteger(_ ip: String) -> UInt32? {
    let octets = ip.split(separator: ".", omittingEmptySubsequences: false)
    guard octets.count == 4 else {
      return nil
    }
    var value: UInt32 = 0
    for octet in octets {
      guard !octet.isEmpty, octet.allSatisfy({ $0.isASCII && $0.isNumber }), let number = UInt32(octet), number <= 255
      else {
        return nil
      }
      value = value << 8 | number
    }
    return value
  }

  /// Whether `ip` is in `cidr`, a bare address being a /32.
  public static func contains(_ cidr: String, _ ip: String) -> Bool {
    let parts = cidr.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count <= 2, let network = toInteger(String(parts[0])), let address = toInteger(ip) else {
      return false
    }
    var prefix = 32
    if parts.count == 2 {
      guard let bits = Int(parts[1]), parts[1].allSatisfy({ $0.isASCII && $0.isNumber }) else {
        return false
      }
      prefix = bits
    }
    guard prefix <= 32 else {
      return false
    }
    let size = UInt64(1) << UInt64(32 - prefix)
    return UInt64(network) / size == UInt64(address) / size
  }

  /// Returns the first CIDR and address where the address is in the CIDR, or nil.
  public static func anyContains(_ cidrs: [String], _ ips: [String]) -> (cidr: String, ip: String)? {
    for cidr in cidrs {
      for ip in ips where contains(cidr, ip) {
        return (cidr, ip)
      }
    }
    return nil
  }
}
