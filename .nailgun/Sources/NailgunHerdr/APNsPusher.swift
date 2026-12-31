import CryptoKit
import Foundation
import MeshCore
import NailgunFoundation
import Security

/// Sends push notifications to the devices of the mesh (`APNsDevices`) through Apple's APNs, signed with the APNs key
/// of the login keychain: a generic password of service `nailgun-apns`, its account the key's ID, its password the
/// `.p8` file in base64. The team is the `apnsTeam` setting. Calls off the main thread.
final class APNsPusher: @unchecked Sendable {
  static let service = "nailgun-apns"
  private static let document = "apns-devices"
  /// APNs refuses a token older than an hour, and one made more than once every 20 minutes.
  private static let tokenLifetime: TimeInterval = 40 * 60

  private let team: () -> String?
  private let log: (String, String) -> Void
  private let lock = NSLock()
  private var token: (value: String, made: Date)?

  init(team: @escaping () -> String?, log: @escaping (String, String) -> Void) {
    self.team = team
    self.log = log
  }

  /// Keeps the token a device registered (`APNsDevices.registerEvent`).
  func register(arguments: [String], from machine: String) {
    lock.withLock {
      var devices = load()
      if devices.register(arguments: arguments, from: machine) {
        save(devices)
        log("Push token of \(machine) kept", "info")
      }
    }
  }

  /// Sends the notification titled `title` saying `body` to every device registered.
  func push(title: String, body: String, machine: String? = nil, terminal: String? = nil) {
    let devices = lock.withLock { load().devices }
    guard !devices.isEmpty else {
      return
    }
    guard let authorization = authorization() else {
      return
    }
    let payload = APNsDevices.payload(title: title, body: body, machine: machine, terminal: terminal)
    for device in devices {
      var request = URLRequest(url: URL(string: "https://\(device.host)/3/device/\(device.token)")!)
      request.httpMethod = "POST"
      request.httpBody = payload
      request.setValue("bearer \(authorization)", forHTTPHeaderField: "authorization")
      request.setValue(APNsDevices.topic, forHTTPHeaderField: "apns-topic")
      request.setValue("alert", forHTTPHeaderField: "apns-push-type")
      request.setValue("10", forHTTPHeaderField: "apns-priority")
      URLSession.shared.dataTask(with: request) { [self] data, response, error in
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 200 else {
          return
        }
        let reason = data.map { String(decoding: $0, as: UTF8.self) } ?? error.map { "\($0)" } ?? ""
        log("Push to \(device.machine) failed (\(status)): \(reason)", "warning")
        if status == 410 || reason.contains("BadDeviceToken") || reason.contains("Unregistered") {
          lock.withLock {
            var devices = load()
            devices.forget(device.token)
            save(devices)
          }
        }
      }.resume()
    }
  }

  /// The signed token APNs takes, made again before it expires; nil, told once, without a key or a team.
  private func authorization() -> String? {
    if let token = lock.withLock({ self.token }), Date().timeIntervalSince(token.made) < Self.tokenLifetime {
      return token.value
    }
    guard let team = team(), !team.isEmpty else {
      log("No apnsTeam setting: no push notification", "warning")
      return nil
    }
    guard let (keyID, pem) = Self.key() else {
      log("No \(Self.service) key in the login keychain: no push notification", "warning")
      return nil
    }
    do {
      let key = try P256.Signing.PrivateKey(pemRepresentation: pem)
      let now = Date()
      let header = Self.base64URL(Data(#"{"alg":"ES256","kid":"\#(keyID)"}"#.utf8))
      let claims = Self.base64URL(Data(#"{"iss":"\#(team)","iat":\#(Int(now.timeIntervalSince1970))}"#.utf8))
      let signature = try key.signature(for: Data("\(header).\(claims)".utf8))
      let value = "\(header).\(claims).\(Self.base64URL(signature.rawRepresentation))"
      lock.withLock { token = (value, now) }
      return value
    } catch {
      log("Could not sign with the APNs key: \(error)", "error")
      return nil
    }
  }

  /// The key's ID and its PEM text, from the login keychain.
  private static func key() -> (String, String)? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecReturnAttributes as String: true, kSecReturnData as String: true,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
      let found = item as? [String: Any], let account = found[kSecAttrAccount as String] as? String,
      let data = found[kSecValueData as String] as? Data
    else {
      return nil
    }
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("-----BEGIN") {
      return (account, text)
    }
    guard let decoded = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else {
      return nil
    }
    return (account, String(decoding: decoded, as: UTF8.self))
  }

  private static func base64URL(_ data: Data) -> String {
    return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  private func load() -> APNsDevices {
    guard let data = try? NailgunStore().document(Self.document),
      let devices = try? JSONDecoder().decode(APNsDevices.self, from: data)
    else {
      return APNsDevices()
    }
    return devices
  }

  private func save(_ devices: APNsDevices) {
    do {
      try NailgunStore().setDocument(Self.document, JSONEncoder().encode(devices))
    } catch {
      log("Could not keep the push tokens: \(error)", "error")
    }
  }
}
