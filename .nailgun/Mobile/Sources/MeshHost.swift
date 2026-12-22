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
  var user: String
  var command = defaultCommand

  /// Whether it has what a link needs.
  var isComplete: Bool {
    return ![name, address, user, command].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
      && (1...65535).contains(port)
  }

  /// The key its host key is remembered under, see `KnownHosts`.
  var endpoint: String {
    return port == 22 ? address : "[\(address)]:\(port)"
  }
}
