import Foundation

extension MeshPairing {
  /// What `mesh pair` shows as a QR code for the iOS app to scan: the machine listening, the addresses the device may
  /// reach it at, tried in turn, its user and the one-time code, as a `nailgun-mesh://pair?…` URL.
  public struct Invitation: Equatable, Sendable {
    public static let scheme = "nailgun-mesh"

    public var name: String
    public var user: String
    public var addresses: [String]
    public var code: String

    public init(name: String, user: String, addresses: [String], code: String) {
      self.name = name
      self.user = user
      self.addresses = addresses
      self.code = code
    }

    /// The URL the QR code holds.
    public var url: String {
      var components = URLComponents()
      components.scheme = Self.scheme
      components.host = "pair"
      components.queryItems =
        [
          URLQueryItem(name: "name", value: name), URLQueryItem(name: "user", value: user),
          URLQueryItem(name: "code", value: code),
        ] + addresses.map { URLQueryItem(name: "address", value: $0) }
      return components.string ?? ""
    }

    /// Reads `text`, a scanned URL, nil when it is not an invitation with a valid code and an address.
    public static func parse(_ text: String) -> Invitation? {
      guard let components = URLComponents(string: text), components.scheme == scheme, components.host == "pair"
      else {
        return nil
      }
      let items = components.queryItems ?? []
      func value(_ name: String) -> String? {
        return items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
      }
      let addresses = items.filter { $0.name == "address" }.compactMap(\.value).filter { !$0.isEmpty }
      guard let name = value("name"), let user = value("user"), let code = value("code").flatMap(normalized),
        !addresses.isEmpty
      else {
        return nil
      }
      return Invitation(name: name, user: user, addresses: addresses, code: code)
    }
  }
}
