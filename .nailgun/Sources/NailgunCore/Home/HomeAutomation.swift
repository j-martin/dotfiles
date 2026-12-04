import Foundation

/// The Home Assistant scenes of `home.automation`, and what they do besides the Home Assistant call.
public enum HomeAutomation {
  /// A Home Assistant scene: its id without the `scene.` prefix, e.g. `desk_off`, and its name.
  public struct Scene: Equatable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
      self.id = id
      self.name = name
    }
  }

  /// Side effects around the Home Assistant scene.
  public enum Effect: Equatable, Sendable {
    case pauseMusic
    case setDefaultVolume
    case sleepMac
  }

  private struct State: Decodable {
    struct Attributes: Decodable {
      var friendlyName: String?

      enum CodingKeys: String, CodingKey {
        case friendlyName = "friendly_name"
      }
    }

    var entityId: String
    var attributes: Attributes?

    enum CodingKeys: String, CodingKey {
      case entityId = "entity_id"
      case attributes
    }
  }

  private static let scenePrefix = "scene."

  /// Returns the scenes of the Home Assistant `/api/states` answer, sorted by name, the name being the friendly name,
  /// else the `title` of the id.
  public static func scenes(states: Data) throws -> [Scene] {
    return try JSONDecoder().decode([State].self, from: states)
      .filter { $0.entityId.hasPrefix(scenePrefix) }
      .map { state in
        let id = String(state.entityId.dropFirst(scenePrefix.count))
        let name = state.attributes?.friendlyName ?? ""
        return Scene(id: id, name: name.isEmpty ? title(id: id) : name)
      }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// Effects done before the scene is turned on.
  public static func before(id: String) -> [Effect] {
    switch id {
    case "office_call_on": return [.pauseMusic]
    case "office_call_off": return [.setDefaultVolume]
    default: return []
    }
  }

  /// Effects done after the scene is requested.
  public static func after(id: String) -> [Effect] {
    return id == "desk_off" ? [.pauseMusic, .sleepMac] : []
  }

  /// Seconds waited before each new try of a scene failing because the network is not up yet, e.g. after waking.
  public static let retryDelays: [TimeInterval] = [2, 4, 8, 12, 15]

  /// Whether a scene failing with the `NSURLErrorDomain` `code` may work once the network is up: offline, host not
  /// found or not reachable, connection lost or timed out.
  public static func isTransient(urlErrorCode code: Int) -> Bool {
    return [-1001, -1003, -1004, -1005, -1009].contains(code)
  }

  /// Returns the scene id as shown in its alert when its name is not known: `office_call_on` -> `Office call on`.
  public static func title(id: String) -> String {
    let words = id.replacingOccurrences(of: "_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
  }
}
