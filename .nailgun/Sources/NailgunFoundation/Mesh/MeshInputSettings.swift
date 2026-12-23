import Foundation
import Yams

/// The sharing of this Mac's keyboard and mouse with the Macs of the mesh beside it (the `meshInput` setting): the
/// machine beyond each edge of its displays, lent the keyboard and mouse once the pointer is pushed against that edge,
/// and the only machines it takes them from. Both Macs name each other, on opposite edges.
public struct MeshInputSettings: Decodable, Equatable, Sendable {
  /// An edge of the displays.
  public enum Side: String, CaseIterable, Sendable {
    case left, right, top, bottom

    /// The edge across from it, where this Mac sits for the machine beyond it.
    public var opposite: Side {
      switch self {
      case .left: return .right
      case .right: return .left
      case .top: return .bottom
      case .bottom: return .top
      }
    }

    /// Whether it runs up and down, its position along it being a height.
    public var isVertical: Bool {
      return self == .left || self == .right
    }
  }

  /// A modifier held to cross an edge, so the pointer crosses only on purpose.
  public enum Modifier: String, Decodable, Sendable {
    case shift, control, option, command
  }

  public static let settingKey = "meshInput"

  /// The machine of the mesh beyond each edge, by its mesh name.
  public var neighbors: [Side: String]
  /// Held to cross, nil to cross by pushing alone.
  public var modifier: Modifier?
  /// Whether the corners of an edge keep the pointer here, so reaching for a hot corner or a menu does not cross.
  public var blockCorners: Bool
  /// How far the pointer moves here for a move of the machine lending its mouse, 1 for as far.
  public var speed: Double

  public init(
    neighbors: [Side: String] = [:], modifier: Modifier? = nil, blockCorners: Bool = true, speed: Double = 1
  ) {
    self.neighbors = neighbors
    self.modifier = modifier
    self.blockCorners = blockCorners
    self.speed = speed
  }

  private enum CodingKeys: String, CodingKey {
    case neighbors, modifier, blockCorners, speed
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    var neighbors: [Side: String] = [:]
    for (name, machine) in try container.decodeIfPresent([String: String].self, forKey: .neighbors) ?? [:] {
      guard let side = Side(rawValue: name) else {
        throw DecodingError.dataCorruptedError(
          forKey: .neighbors, in: container,
          debugDescription: "No edge \(name): one of \(Side.allCases.map(\.rawValue).joined(separator: ", "))")
      }
      neighbors[side] = machine
    }
    self.init(
      neighbors: neighbors, modifier: try container.decodeIfPresent(Modifier.self, forKey: .modifier),
      blockCorners: try container.decodeIfPresent(Bool.self, forKey: .blockCorners) ?? true,
      speed: try container.decodeIfPresent(Double.self, forKey: .speed) ?? 1)
  }

  /// Returns the edge beyond which `machine` sits, nil when it is no neighbor: a machine this Mac takes no keyboard
  /// or mouse from.
  public func side(of machine: String) -> Side? {
    return Side.allCases.first { neighbors[$0] == machine }
  }

  /// Returns the setting of `paths`, nil when there is none; an invalid one throws.
  public static func load(paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath]) throws
    -> MeshInputSettings?
  {
    var errors: [String] = []
    let settings = YAMLSettings.merged(paths: paths) { path, error in errors.append("\(path): \(error)") }
    guard errors.isEmpty else {
      throw MeshFailure(description: "Could not read the settings, " + errors.joined(separator: ", "))
    }
    guard let node = settings[settingKey] else {
      return nil
    }
    do {
      return try YAMLDecoder().decode(MeshInputSettings.self, from: node)
    } catch {
      throw MeshFailure(description: "Invalid \(settingKey) setting: \(error)")
    }
  }

  /// Returns what it shares, one line per neighbor, e.g. `right: studio`.
  public func text() -> String {
    guard !neighbors.isEmpty else {
      return "No neighbor: the \(Self.settingKey) setting names none."
    }
    var lines = Side.allCases.compactMap { side in neighbors[side].map { "\(side.rawValue): \($0)" } }
    if let modifier {
      lines.append("Crossing while holding \(modifier.rawValue)")
    }
    return lines.joined(separator: "\n")
  }
}

/// The keyboard and mouse sharing as set here rather than in the settings, in the `mesh-input` document of
/// `NailgunStore`: whether it is off (`mesh input off` until `on`, on by default), and where each Mac placed with
/// `mesh input place` sits, the other Mac told so it places this one across.
public struct MeshInputStore {
  static let document = "mesh-input"

  struct State: Codable, Equatable {
    var off: Bool
    /// The machine beyond each edge, by the edge's name.
    var neighbors: [String: String]?
  }

  private let storePath: String

  public init(storePath: String = NailgunStore.defaultPath) {
    self.storePath = storePath
  }

  /// Whether the sharing was turned off here; false when never set or unreadable.
  public var isOff: Bool {
    return state.off
  }

  /// The machines placed beside this Mac, by edge.
  public var neighbors: [MeshInputSettings.Side: String] {
    var neighbors: [MeshInputSettings.Side: String] = [:]
    for (name, machine) in state.neighbors ?? [:] {
      if let side = MeshInputSettings.Side(rawValue: name) {
        neighbors[side] = machine
      }
    }
    return neighbors
  }

  /// Records that the sharing is off, or on again.
  public func set(off: Bool) throws {
    var state = state
    state.off = off
    try write(state)
  }

  /// Places `machine` beyond the `side` edge, the machine there before, if any, no longer beside this Mac; nil
  /// `side` takes it away.
  public func place(_ machine: String, at side: MeshInputSettings.Side?) throws {
    var state = state
    var neighbors = (state.neighbors ?? [:]).filter { $0.value != machine }
    if let side {
      neighbors[side.rawValue] = machine
    }
    state.neighbors = neighbors
    try write(state)
  }

  private var state: State {
    return (try? NailgunStore(path: storePath))?.read(Self.document, as: State.self) ?? State(off: false)
  }

  private func write(_ state: State) throws {
    try NailgunStore(path: storePath).setDocument(Self.document, JSONEncoder().encode(state))
  }
}

extension MeshInputSettings {
  /// Returns the settings with the machines `placed` with `mesh input place` (`MeshInputStore`), which win over the
  /// setting: each takes its edge, and leaves the edge the setting gave it.
  public func placing(_ placed: [Side: String]) -> MeshInputSettings {
    var settings = self
    let machines = Set(placed.values)
    settings.neighbors = neighbors.filter { !machines.contains($0.value) }.merging(placed) { $1 }
    return settings
  }
}
