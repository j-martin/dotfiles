import Foundation
import NailgunFoundation

/// How often and how recently each launcher result was picked, ranked like zoxide: the pick count weighted by the age
/// of the last pick.
public struct Frecency: Codable, Equatable, Sendable {
  /// Picks of one result.
  public struct Visit: Codable, Equatable, Sendable {
    public var count: Int
    public var last: Date
  }

  public private(set) var entries: [String: Visit]
  /// Number of results kept, the lowest scores being dropped past it.
  public var limit: Int

  public init(entries: [String: Visit] = [:], limit: Int = 500) {
    self.entries = entries
    self.limit = limit
  }

  /// Records a pick of `key` at `date`.
  public mutating func record(_ key: String, at date: Date) {
    var visit = entries[key] ?? Visit(count: 0, last: date)
    visit.count += 1
    visit.last = max(visit.last, date)
    entries[key] = visit
    if entries.count > limit {
      // The pick just recorded stays; the others go lowest score first, then oldest.
      let dropped = entries.filter { $0.key != key }
        .sorted { (score($0.key, now: date), $0.value.last) < (score($1.key, now: date), $1.value.last) }
        .prefix(entries.count - limit)
      for entry in dropped {
        entries[entry.key] = nil
      }
    }
  }

  /// Returns the score of `key` at `now`, 0 when never picked.
  public func score(_ key: String, now: Date) -> Double {
    guard let visit = entries[key] else {
      return 0
    }
    let age = now.timeIntervalSince(visit.last)
    let weight: Double = age < 3_600 ? 4 : age < 86_400 ? 2 : age < 604_800 ? 0.5 : 0.25
    return Double(visit.count) * weight
  }

  /// The JSON file it was saved in before the `NailgunStore`, imported once.
  static let legacyPath = Paths.expand("~/.local/share/nailgun/launcher.json")

  /// Returns the frecency saved in the store at `path` (its `launcher` document), empty when missing or unreadable.
  public static func read(path: String = NailgunStore.defaultPath) -> Frecency {
    return (try? NailgunStore(path: path))?.read("launcher", as: Frecency.self, legacy: legacyPath) ?? Frecency()
  }

  /// Saves it to the store at `path`.
  public func write(path: String = NailgunStore.defaultPath) throws {
    try NailgunStore(path: path).write("launcher", self)
  }
}
