import CoreGraphics

/// Where an alert shows: at the top or the bottom of the screen, or away from the text cursor (`caret`), on the half
/// of the screen it is not in, else at the bottom when the app does not expose it.
public enum AlertPlacement: String, Decodable, Equatable, Sendable {
  case top
  case bottom
  case caret

  /// Returns the edge of a screen of `frame` the alerts stack from, the text cursor at `caretY` (screen coordinates,
  /// the origin at the bottom), nil when unknown.
  public func edge(caretY: CGFloat?, frame: CGRect) -> AlertLayout.Edge {
    switch self {
    case .top:
      return .top
    case .bottom:
      return .bottom
    case .caret:
      return AlertLayout.edge(awayFromCaretY: caretY, frame: frame)
    }
  }
}

/// The `alerts` settings of nailgun.yaml: where alerts show, and per app, for those whose text cursor Accessibility
/// does not tell, e.g. Herdr, its prompts at the bottom.
public struct AlertSettings: Decodable, Equatable, Sendable {
  /// The apps whose alerts show at the top by default: their text cursor is unknown, and usually at the bottom.
  public static let defaultApps: [String: AlertPlacement] = ["dev.herdr.app": .top]

  public var placement: AlertPlacement
  /// Placements by bundle identifier or app name, overriding `placement` while the app is frontmost.
  public var apps: [String: AlertPlacement]

  public init(placement: AlertPlacement = .caret, apps: [String: AlertPlacement] = Self.defaultApps) {
    self.placement = placement
    self.apps = apps
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    placement = try container.decodeIfPresent(AlertPlacement.self, forKey: .placement) ?? .caret
    apps = try container.decodeIfPresent([String: AlertPlacement].self, forKey: .apps) ?? Self.defaultApps
  }

  /// Returns the placement while the app of `bundleID` and `name` is frontmost.
  public func placement(bundleID: String?, name: String?) -> AlertPlacement {
    return bundleID.flatMap { apps[$0] } ?? name.flatMap { apps[$0] } ?? placement
  }

  private enum CodingKeys: String, CodingKey {
    case placement
    case apps
  }
}
