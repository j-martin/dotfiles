import Foundation

/// Whether focusing an agent in Herdr pauses the media (`AgentFocusPause`): the `agentFocusPausesMedia` of the `herdr`
/// setting until turned on or off from the menu, then that, kept in the `agent-focus-pause` document of `NailgunStore`
/// so a restart keeps it.
public struct AgentFocusPauseSwitch {
  /// The document of the switch in `NailgunStore`.
  static let document = "agent-focus-pause"

  struct State: Codable, Equatable {
    var enabled: Bool
  }

  private let storePath: String

  public init(storePath: String = NailgunStore.defaultPath) {
    self.storePath = storePath
  }

  /// Whether the focus pauses the media: as last turned on or off, else `setting`.
  public func isEnabled(setting: Bool) -> Bool {
    return (try? NailgunStore(path: storePath))?.read(Self.document, as: State.self)?.enabled ?? setting
  }

  /// Records whether the focus pauses the media from now on.
  public func set(enabled: Bool) throws {
    try NailgunStore(path: storePath).setDocument(Self.document, JSONEncoder().encode(State(enabled: enabled)))
  }
}
