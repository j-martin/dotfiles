import Foundation

/// The clipboard pulled from another Mac of the mesh (`mesh clipboard`): only on demand, from the Mac the keyboard and
/// mouse were last shared with, asking first between a work and a personal Mac, so nothing leaks between them by
/// itself.
public enum MeshClipboard {
  /// Asks a Mac for its clipboard: it replies its kind (`MachineEnv`) and its clipboard's text, empty without one.
  public static let event = "clipboard.get"
  /// How long the pull waits for the other Mac.
  public static let timeout = 3.0

  /// What the other Mac replied.
  public struct Clip: Equatable, Sendable {
    /// Its kind, e.g. `work` or `personal`.
    public var env: String
    public var text: String

    public init(env: String, text: String) {
      self.env = env
      self.text = text
    }

    /// Reads the reply's arguments, nil when they are not one.
    public init?(reply: [String]) {
      guard reply.count == 2 else {
        return nil
      }
      self.init(env: reply[0], text: reply[1])
    }

    /// Its reply's arguments.
    public var reply: [String] {
      return [env, text]
    }

    /// Whether pasting it on a Mac of kind `here` asks first: the kinds differ, e.g. a work clip on a personal Mac.
    public func asks(here: String) -> Bool {
      return env != here
    }

    /// Its first line, cut to `limit` characters, to show before asking.
    public func preview(limit: Int = 80) -> String {
      let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
      let lines = text.split(whereSeparator: \.isNewline).count
      let cut = line.count > limit ? String(line.prefix(limit)) + "…" : line
      return lines > 1 ? "\(cut) (+\(lines - 1) lines)" : cut
    }
  }
}
