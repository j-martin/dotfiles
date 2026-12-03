import Foundation

/// The `autoCopySelection` settings of the clipboard history: whether selecting text copies it, like iTerm and Herdr.
public struct AutoCopySelectionConfig: Equatable, Sendable, Codable {
  /// Whether a selection is copied, also toggled by Copy Selections in the menu bar menu.
  public var enabled = false
  /// Bundle IDs of the apps whose selection Accessibility does not expose, copied with ⌘C instead.
  public var copyApps: [String] = []
  /// Bundle IDs of the apps never copied from, e.g. terminals copying their selection themselves.
  public var skipApps = ["dev.herdr.app", "com.googlecode.iterm2"]

  public init(enabled: Bool = false, copyApps: [String] = [], skipApps: [String]? = nil) {
    self.enabled = enabled
    self.copyApps = copyApps
    self.skipApps = skipApps ?? self.skipApps
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = AutoCopySelectionConfig()
    enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
    copyApps = try container.decodeIfPresent([String].self, forKey: .copyApps) ?? defaults.copyApps
    skipApps = try container.decodeIfPresent([String].self, forKey: .skipApps) ?? defaults.skipApps
  }
}

/// Copies the text selected with the mouse, like iTerm and Herdr do.
public enum AutoCopySelection {
  /// Pasteboard type marking a copy of a selection, so the history flags it.
  public static let pasteboardType = "dev.nailgun.selection"
  /// Points the mouse moves while pressed for a drag that selects text.
  public static let dragDistance = 4.0

  /// How the selection of an app is read.
  public enum Method: Equatable, Sendable {
    /// Not copied.
    case skip
    /// Read through Accessibility.
    case accessibility
    /// Read through Accessibility, else copied with ⌘C.
    case accessibilityOrCopy
  }

  /// Returns whether a click may have selected text: a drag, a double or triple click selecting a word or a line, or
  /// a shift click extending a selection.
  public static func selects(from start: CGPoint, to end: CGPoint, clickCount: Int, shift: Bool) -> Bool {
    return clickCount >= 2 || shift || hypot(end.x - start.x, end.y - start.y) >= dragDistance
  }

  /// Returns how the selection of `app` is read, never for its skipped apps nor the `exceptions` of the history, e.g.
  /// password managers.
  public static func method(app: String?, config: AutoCopySelectionConfig, exceptions: ClipboardExceptions) -> Method {
    guard config.enabled, let app, !config.skipApps.contains(app), !exceptions.apps.contains(app) else {
      return .skip
    }
    return config.copyApps.contains(app) ? .accessibilityOrCopy : .accessibility
  }
}
