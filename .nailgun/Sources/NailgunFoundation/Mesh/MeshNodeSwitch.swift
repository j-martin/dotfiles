import Foundation

/// Whether this machine's mesh node runs: on by default, off from `daemon mesh stop` until `daemon mesh start`, kept in
/// the `mesh-node` document of `NailgunStore`, so a restart of the daemon or of the machine keeps it.
public struct MeshNodeSwitch {
  /// The document of the switch in `NailgunStore`.
  static let document = "mesh-node"

  struct State: Codable, Equatable {
    var stopped: Bool
  }

  private let storePath: String

  public init(storePath: String = NailgunStore.defaultPath) {
    self.storePath = storePath
  }

  /// Whether the node was stopped here; false when never set or unreadable, so the node starts by default.
  public var isStopped: Bool {
    return (try? NailgunStore(path: storePath))?.read(Self.document, as: State.self)?.stopped ?? false
  }

  /// Records that the node is stopped, or runs again.
  public func set(stopped: Bool) throws {
    try NailgunStore(path: storePath).setDocument(Self.document, JSONEncoder().encode(State(stopped: stopped)))
  }
}
