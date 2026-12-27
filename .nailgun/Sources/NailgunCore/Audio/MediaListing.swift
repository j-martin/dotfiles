import Foundation
import MeshCore

/// The media sessions of every machine of the mesh, as `nailgun apps media list` prints them: each one playing or
/// paused, and, when nothing plays anywhere, the one a resume plays (`MediaMesh.choose`, then that machine's player).
public enum MediaListing {
  /// The mesh event replying a machine's sessions and what it would resume (`reply`).
  public static let event = "media.sessions"

  /// One session of one machine.
  public struct Entry: Encodable, Equatable, Sendable {
    public var session: MediaSession
    public var machine: String
    /// Whether it is another machine's.
    public var remote: Bool
    /// Whether a resume plays it: only one entry, and only while nothing plays.
    public var resumesNext: Bool

    /// `playing` or `paused`.
    public var state: String {
      return session.playing ? "playing" : "paused"
    }

    private enum Keys: String, CodingKey {
      case machine, remote, state, resumesNext
    }

    public func encode(to encoder: Encoder) throws {
      try session.encode(to: encoder)
      var container = encoder.container(keyedBy: Keys.self)
      try container.encode(machine, forKey: .machine)
      try container.encode(remote, forKey: .remote)
      try container.encode(state, forKey: .state)
      try container.encode(resumesNext, forKey: .resumesNext)
    }

    /// One line: its machine, whether it plays, its app and title, then `(resumes next)` for the one a resume plays.
    public var line: String {
      return "\(machine): \(session.line)" + (resumesNext ? " (resumes next)" : "")
    }
  }

  /// What one machine replied.
  public struct Machine: Equatable, Sendable {
    public var name: String
    public var sessions: [MediaSession]
    /// The app a resume there plays, nil when its last pause paused nothing.
    public var resumes: String?
    /// What its last pause paused and when, nil when nothing.
    public var paused: MediaMesh.Paused?

    public init(name: String, sessions: [MediaSession], resumes: String? = nil, paused: MediaMesh.Paused? = nil) {
      self.name = name
      self.sessions = sessions
      self.resumes = resumes
      self.paused = paused
    }
  }

  /// Returns the reply of `event`: the sessions as JSON, the app a resume plays, then `MediaMesh.reply` of the pause.
  public static func reply(sessions: [MediaSession], resumes: String?, pausedAt: Date?, musicOnly: Bool) -> [String] {
    let json = (try? JSONEncoder().encode(sessions)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    let pause = pausedAt.map { MediaMesh.reply(pausedAt: $0, musicOnly: musicOnly) } ?? []
    return [json, resumes ?? ""] + pause
  }

  /// Reads the reply of `machine` to `event`, nil when it is not one.
  public static func machine(_ name: String, reply arguments: [String]) -> Machine? {
    guard arguments.count >= 2, let sessions = try? MediaSession.parse(Data(arguments[0].utf8)) else {
      return nil
    }
    return Machine(
      name: name, sessions: sessions, resumes: arguments[1].isEmpty ? nil : arguments[1],
      paused: MediaMesh.paused(by: name, reply: Array(arguments.dropFirst(2))))
  }

  /// Returns the entries of `machines`, `here` first, then by machine; the session a resume plays marked when none
  /// plays.
  public static func entries(_ machines: [Machine], here: String) -> [Entry] {
    let sorted = machines.sorted { ($0.name == here ? 0 : 1, $0.name) < ($1.name == here ? 0 : 1, $1.name) }
    var entries = sorted.flatMap { machine in
      machine.sessions.map {
        Entry(session: $0, machine: machine.name, remote: machine.name != here, resumesNext: false)
      }
    }
    guard !entries.contains(where: { $0.session.playing }),
      let chosen = MediaMesh.choose(machines.compactMap(\.paused)),
      let app = machines.first(where: { $0.name == chosen })?.resumes,
      let index = entries.firstIndex(where: { $0.machine == chosen && $0.session.bundleIdentifier == app })
    else {
      return entries
    }
    entries[index].resumesNext = true
    return entries
  }
}
