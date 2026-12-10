import Foundation

/// The scheduled upkeep of the spaces (`space prune`): deleting old archives and finding idle scratch spaces and merged ones.
public struct SpaceMaintenance {
  /// The file of an archived space holding when it was archived.
  public static let archivedAtFile = ".archived-at"

  public var store: SpaceStore
  public var terminals: SpaceTerminals
  public var now: Date

  /// Returns the upkeep of `store`'s spaces.
  public init(store: SpaceStore, terminals: SpaceTerminals, now: Date = Date()) {
    self.store = store
    self.terminals = terminals
    self.now = now
  }

  /// Returns the archived spaces archived more than `days` ago: by their `.archived-at`, else their folder's date.
  public func expiredArchives(days: Int) -> [Space] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    return store.list(archived: true).filter { space in
      let marked = (try? String(contentsOfFile: space.path + "/" + Self.archivedAtFile, encoding: .utf8))
        .flatMap { ISO8601DateFormatter().date(from: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
      return (marked ?? modified(space.path) ?? now) < limit
    }
  }

  /// Deletes the archived spaces archived more than `days` ago. Returns them.
  @discardableResult
  public func prune(days: Int) throws -> [Space] {
    let expired = expiredArchives(days: days)
    for space in expired {
      try FileManager.default.removeItem(atPath: space.path)
    }
    return expired
  }

  /// Returns the scratch spaces without terminals whose folder, `space.yaml` and `NOTES.md` are all older than
  /// `days`.
  public func idleScratch(days: Int) throws -> [Space] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    return try store.list().filter { space in
      guard space.kind == .scratch else {
        return false
      }
      let dates = [space.path, space.configPath, space.path + "/NOTES.md"].compactMap(modified)
      guard (dates.max() ?? now) < limit else {
        return false
      }
      return try terminals.terminals(of: space).isEmpty
    }
  }

  /// Returns the dated spaces whose PRs are all merged or closed, one at least merged: their work is in, so they can
  /// be removed, their tickets moved to Done.
  public static func merged(_ spaces: [Space]) -> [Space] {
    return spaces.filter { space in
      let prs = space.config.prs
      return space.kind != .undated && prs.contains { $0.state == "merged" }
        && prs.allSatisfy { $0.state == "merged" || $0.state == "closed" }
    }
  }

  private func modified(_ path: String) -> Date? {
    return (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
  }
}
