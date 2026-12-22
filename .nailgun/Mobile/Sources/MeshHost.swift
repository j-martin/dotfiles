import Foundation

/// A machine of the mesh the app links to over SSH, as the hosts of nailgun's `mesh` setting.
struct MeshHost: Codable, Equatable, Hashable, Identifiable, Sendable {
  /// What `nailgun-core daemon mesh serve` is run as there by default, as a Mac's or a Linux box's link does.
  static let defaultCommand = "~/bin/nailgun-core daemon mesh serve"

  var id = UUID()
  /// Its name in the mesh: the `name` of its own setting, else its short host name.
  var name: String
  /// Its address: a host name, a Tailscale name or an IP address.
  var address: String
  var port = 22
  /// Other host names or IP addresses of the same machine, tried in turn after `address` while the link fails, e.g.
  /// its Tailscale name away from home.
  var alternatives: [String] = []
  var user: String
  var command = defaultCommand

  /// Whether it has what a link needs.
  var isComplete: Bool {
    return ![name, address, user, command].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
      && (1...65535).contains(port)
  }

  /// Its address, then its alternatives, in the order the links try them.
  var addresses: [String] {
    let others = alternatives.map { $0.trimmingCharacters(in: .whitespaces) }
    return [address] + others.filter { !$0.isEmpty && $0 != address }
  }

  /// The key its host key is remembered under, see `KnownHosts`.
  var endpoint: String {
    return endpoint(of: address)
  }

  /// The key the host key of `address`, one of its `addresses`, is remembered under.
  func endpoint(of address: String) -> String {
    return port == 22 ? address : "[\(address)]:\(port)"
  }
}

extension MeshHost {
  private enum CodingKeys: String, CodingKey {
    case id, name, address, port, alternatives, user, command
  }

  /// Reads a host as saved, the hosts saved before `alternatives` included.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try container.decode(UUID.self, forKey: .id), name: try container.decode(String.self, forKey: .name),
      address: try container.decode(String.self, forKey: .address),
      port: try container.decodeIfPresent(Int.self, forKey: .port) ?? 22,
      alternatives: try container.decodeIfPresent([String].self, forKey: .alternatives) ?? [],
      user: try container.decode(String.self, forKey: .user),
      command: try container.decodeIfPresent(String.self, forKey: .command) ?? Self.defaultCommand)
  }
}
