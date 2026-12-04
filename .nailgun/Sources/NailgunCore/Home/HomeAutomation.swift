import Foundation

/// The Home Assistant scenes of `home.automation`, and what they do besides the Home Assistant call.
public enum HomeAutomation {
  /// A scene and its command, e.g. `desk`, `off` for `scene.desk_off`.
  public struct Scene: Codable, Equatable, Sendable {
    public var name: String
    public var command: String

    public init(name: String, command: String) {
      self.name = name
      self.command = command
    }

    /// As shown in its alert and the picker, e.g. `Office call on`.
    public var title: String {
      return HomeAutomation.title(scene: name, command: command)
    }
  }

  /// The scenes of the `home.pick` picker without `homeAutomationScenes` in `nailgun.yaml`.
  public static let defaultScenes: [Scene] = [
    Scene(name: "coffee", command: "on"),
    Scene(name: "desk", command: "on"),
    Scene(name: "desk", command: "off"),
    Scene(name: "office_call", command: "on"),
    Scene(name: "office_call", command: "off"),
    Scene(name: "office_light", command: "on"),
    Scene(name: "office_light", command: "off"),
  ]

  /// Side effects around the Home Assistant scene.
  public enum Effect: Equatable, Sendable {
    case pauseMusic
    case setDefaultVolume
    case sleepMac
  }

  /// Effects done before the scene is turned on.
  public static func before(scene: String, command: String) -> [Effect] {
    guard scene == "office_call" else {
      return []
    }
    return [command == "on" ? .pauseMusic : .setDefaultVolume]
  }

  /// Seconds waited before each new try of a scene failing because the network is not up yet, e.g. after waking.
  public static let retryDelays: [TimeInterval] = [2, 4, 8, 12, 15]

  /// Whether a scene failing with the `NSURLErrorDomain` `code` may work once the network is up: offline, host not
  /// found or not reachable, connection lost or timed out.
  public static func isTransient(urlErrorCode code: Int) -> Bool {
    return [-1001, -1003, -1004, -1005, -1009].contains(code)
  }

  /// Returns the scene as shown in its alert: `office_call`, `on` -> `Office call on`.
  public static func title(scene: String, command: String) -> String {
    let words = scene.replacingOccurrences(of: "_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst() + " " + command
  }

  /// Effects done after the scene is requested.
  public static func after(scene: String, command: String) -> [Effect] {
    return scene == "desk" && command == "off" ? [.pauseMusic, .sleepMac] : []
  }
}
