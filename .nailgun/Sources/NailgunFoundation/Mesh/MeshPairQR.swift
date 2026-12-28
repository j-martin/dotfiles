import Foundation
import MeshCore

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// The QR code `mesh pair` shows for the iOS app to scan (`MeshPairing.Invitation`): this machine, the addresses the
/// device may reach it at, and the code.
public enum MeshPairQR {
  /// The invitation of this machine for `code`.
  public static func invitation(name: String, code: String) -> MeshPairing.Invitation {
    return MeshPairing.Invitation(
      name: name, user: NSUserName(), addresses: addresses(), code: code)
  }

  /// The addresses a device may reach this machine at, most lasting first: its host name (`.local` on a Mac), its
  /// Tailscale name, then its private IPv4 addresses.
  static func addresses() -> [String] {
    var addresses: [String] = []
    let host = MachineEnv.hostName()
    #if canImport(Darwin)
      addresses.append(host.contains(".") ? host : host + ".local")
      // Bonjour's name, which differs from the host name a network gives, e.g. `mac1624.local` for `mac.home.lan`.
      if let local = try? Shell.run("/usr/sbin/scutil", ["--get", "LocalHostName"]) {
        let name = String(decoding: local, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
          addresses.append(name + ".local")
        }
      }
    #else
      addresses.append(host)
    #endif
    if let tailscale = tailscaleName() {
      addresses.append(tailscale)
    }
    addresses += privateIPv4()
    var seen = Set<String>()
    return addresses.filter { seen.insert($0).inserted }
  }

  private static func tailscaleName() -> String? {
    guard Shell.has("tailscale"), let data = try? Shell.run("tailscale", ["status", "--json"]),
      let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let me = status["Self"] as? [String: Any], let name = me["DNSName"] as? String, !name.isEmpty
    else {
      return nil
    }
    return name.hasSuffix(".") ? String(name.dropLast()) : name
  }

  /// The IPv4 addresses of the interfaces up in the private ranges and Tailscale's (100.64.0.0/10).
  static func privateIPv4() -> [String] {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else {
      return []
    }
    defer { freeifaddrs(list) }
    var addresses: [String] = []
    for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
      guard let address = pointer.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET),
        !isVirtual(String(cString: pointer.pointee.ifa_name))
      else {
        continue
      }
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      guard
        getnameinfo(
          address, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
          == 0
      else {
        continue
      }
      let text = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
      if isPrivate(text) {
        addresses.append(text)
      }
    }
    return addresses
  }

  /// Whether the interface `name` only reaches containers or virtual machines on this machine, e.g. Docker's bridges.
  static func isVirtual(_ name: String) -> Bool {
    return ["docker", "br-", "veth", "virbr", "vmnet", "bridge", "cni", "flannel", "lxc", "lxd"].contains {
      name.hasPrefix($0)
    }
  }

  /// Whether `address`, an IPv4 address, is in a private range or Tailscale's.
  static func isPrivate(_ address: String) -> Bool {
    let parts = address.split(separator: ".").compactMap { Int($0) }
    guard parts.count == 4 else {
      return false
    }
    switch (parts[0], parts[1]) {
    case (10, _), (192, 168): return true
    case (172, 16...31): return true
    case (100, 64...127): return true
    default: return false
    }
  }

  /// The QR code of `text` drawn for a terminal with `qrencode`, nil without it.
  public static func terminalCode(_ text: String) -> String? {
    guard Shell.has("qrencode"), let data = try? Shell.run("qrencode", ["-t", "UTF8", "-m", "2", text]) else {
      return nil
    }
    return String(decoding: data, as: UTF8.self)
  }
}
