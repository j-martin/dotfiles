import Foundation

/// The devices a machine sends push notifications to through Apple (APNs), e.g. an agent needing the user
/// (`AgentAlert`): each iOS app registers its token over the mesh (`registerEvent`) while linked, and each machine
/// keeps it, so the notification reaches the device with the app closed.
public struct APNsDevices: Codable, Equatable, Sendable {
  public static let registerEvent = "apns.register"
  /// The app's bundle identifier, the topic of its notifications.
  public static let topic = "ca.jmartin.nailgun.mobile"

  /// A device's token, its environment and the machine of the mesh it is.
  public struct Device: Codable, Equatable, Sendable {
    public var token: String
    /// `development` (a build signed for development) or `production` (TestFlight, the App Store).
    public var environment: String
    public var machine: String
    public var updated: Date

    public init(token: String, environment: String, machine: String, updated: Date) {
      self.token = token
      self.environment = environment
      self.machine = machine
      self.updated = updated
    }

    /// The APNs server for its environment.
    public var host: String {
      return environment == "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com"
    }
  }

  public var devices: [Device] = []

  public init(devices: [Device] = []) {
    self.devices = devices
  }

  /// Keeps the token of `register`'s `arguments` (`[token, environment]`) from `machine`, replacing the machine's
  /// earlier one; returns false when they are not a token.
  public mutating func register(arguments: [String], from machine: String, at date: Date = Date()) -> Bool {
    guard let token = arguments.first, token.count >= 32, token.allSatisfy(\.isHexDigit) else {
      return false
    }
    let environment = arguments.count > 1 && arguments[1] == "production" ? "production" : "development"
    devices.removeAll { $0.machine == machine || $0.token == token }
    devices.append(Device(token: token, environment: environment, machine: machine, updated: date))
    return true
  }

  /// Forgets `token`, which APNs refused (the app removed, or a token replaced).
  public mutating func forget(_ token: String) {
    devices.removeAll { $0.token == token }
  }

  /// The body of a notification titled `title` saying `body`, naming the agent's `machine` and `terminal` when given,
  /// which the app attaches to once the notification is tapped (`agent(in:)`).
  public static func payload(title: String, body: String, machine: String? = nil, terminal: String? = nil) -> Data {
    var object: [String: Any] = ["aps": ["alert": ["title": title, "body": body], "sound": "default"]]
    if let machine, let terminal {
      object["agent"] = ["machine": machine, "terminal": terminal]
    }
    return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
  }

  /// Returns the agent's machine and terminal a notification's `userInfo` names, nil when it names none.
  public static func agent(in userInfo: [AnyHashable: Any]) -> (machine: String, terminal: String)? {
    guard let agent = userInfo["agent"] as? [String: Any], let machine = agent["machine"] as? String,
      let terminal = agent["terminal"] as? String, MeshAgent.isAddress(terminal)
    else {
      return nil
    }
    return (machine, terminal)
  }

  /// Returns the hexadecimal text of a device token as iOS gives it.
  public static func hex(_ token: Data) -> String {
    return token.map { String(format: "%02x", $0) }.joined()
  }
}
