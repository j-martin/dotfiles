import CryptoKit
import Foundation
import NIOSSH
import Security

/// This device's SSH key, made once and kept in the Keychain, on this device only: the hosts of the mesh authorize its
/// public key, as each Mac authorizes its `~/.ssh/host-<host>` keys.
struct DeviceKey: Sendable {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  private static let service = "dev.nailgun.mobile.ssh-key"
  private static let account = "ed25519"

  let privateKey: Curve25519.Signing.PrivateKey  // gitleaks:allow, a type, not a key

  /// The key for SSH.
  var sshKey: NIOSSHPrivateKey {
    return NIOSSHPrivateKey(ed25519Key: privateKey)
  }

  /// The line to add to `~/.ssh/authorized_keys` on each host, with `comment` naming the device.
  func authorizedKey(comment: String) -> String {
    return String(openSSHPublicKey: sshKey.publicKey) + " " + comment
  }

  /// Returns the key of the Keychain, making and saving it the first time.
  static func load() throws -> DeviceKey {
    if let data = try read() {
      return DeviceKey(privateKey: try Curve25519.Signing.PrivateKey(rawRepresentation: data))
    }
    let key = Curve25519.Signing.PrivateKey()
    try save(key.rawRepresentation)
    return DeviceKey(privateKey: key)
  }

  private static var query: [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }

  private static func read() throws -> Data? {
    var search = query
    search[kSecReturnData as String] = true
    search[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: AnyObject?
    let status = SecItemCopyMatching(search as CFDictionary, &result)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess, let data = result as? Data else {
      throw Failure(description: "Could not read the SSH key from the Keychain: \(message(status))")
    }
    return data
  }

  private static func message(_ status: OSStatus) -> String {
    let text = SecCopyErrorMessageString(status, nil) as String?
    return text.map { "\($0) (\(status))" } ?? "\(status)"
  }

  private static func save(_ data: Data) throws {
    var item = query
    item[kSecValueData as String] = data
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw Failure(description: "Could not save the SSH key in the Keychain: \(message(status))")
    }
  }
}
