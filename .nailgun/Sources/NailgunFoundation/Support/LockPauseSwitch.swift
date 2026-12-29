import Foundation

/// Whether locking the screen pauses the media: on until turned off from the menu, kept in the `lock-pause` document
/// of `NailgunStore` so a restart keeps it.
public struct LockPauseSwitch {
  /// The document of the switch in `NailgunStore`.
  static let document = "lock-pause"

  struct State: Codable, Equatable {
    var enabled: Bool
  }

  private let storePath: String

  public init(storePath: String = NailgunStore.defaultPath) {
    self.storePath = storePath
  }

  /// Whether locking the screen pauses the media: as last turned on or off, else on.
  public var isEnabled: Bool {
    return (try? NailgunStore(path: storePath))?.read(Self.document, as: State.self)?.enabled ?? true
  }

  /// Records whether locking the screen pauses the media from now on.
  public func set(enabled: Bool) throws {
    try NailgunStore(path: storePath).write(Self.document, State(enabled: enabled))
  }
}
