import Foundation

/// The scheduled upkeep of the spaces (`space prune`): deleting old archives, archiving idle intake directories and finding
/// idle scratch spaces and merged ones.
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

  /// Returns when `space` was archived: its `.archived-at`, else its directory's last change; nil when neither is known.
  public static func archivedAt(_ space: Space) -> Date? {
    let marked = (try? String(contentsOfFile: space.path + "/" + archivedAtFile, encoding: .utf8))
      .flatMap { ISO8601DateFormatter().date(from: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return marked ?? (try? FileManager.default.attributesOfItem(atPath: space.path))?[.modificationDate] as? Date
  }

  /// Returns the archived spaces archived more than `days` ago: by their `.archived-at`, else their directory's date.
  public func expiredArchives(days: Int) -> [Space] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    return store.list(archived: true).filter { space in
      return (Self.archivedAt(space) ?? now) < limit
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

  /// Returns the intake agents' directories (`<root>/intake/<date-time>-<slug>`, see `SpaceIntake`) without terminals whose
  /// directory and Markdown notes are all older than `days`.
  public func idleIntakes(days: Int) throws -> [Space] {
    let limit = now.addingTimeInterval(-Double(days) * 86400)
    let intake = store.root + "/" + SpaceIntake.space
    let names = (try? FileManager.default.contentsOfDirectory(atPath: intake)) ?? []
    return try names.sorted().compactMap { name -> Space? in
      let path = intake + "/" + name
      var directory: ObjCBool = false
      guard !name.hasPrefix("."), FileManager.default.fileExists(atPath: path, isDirectory: &directory),
        directory.boolValue
      else {
        return nil
      }
      let notes = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
        .filter { $0.hasSuffix(".md") }.map { path + "/" + $0 }
      guard (([path] + notes).compactMap(modified).max() ?? now) < limit else {
        return nil
      }
      let space = Space(path: path)
      return try terminals.terminals(of: space).isEmpty ? space : nil
    }
  }

  /// Moves the intake directories idle for `days` (see `idleIntakes`) to the archive, marked archived now, so they are
  /// deleted with the other archives. Returns their archived paths.
  @discardableResult
  public func archiveIntakes(days: Int) throws -> [String] {
    let archive = store.root + "/" + SpaceStore.archiveDirectory
    var archived: [String] = []
    for intake in try idleIntakes(days: days) {
      try FileManager.default.createDirectory(atPath: archive, withIntermediateDirectories: true)
      var target = archive + "/" + SpaceIntake.space + "-" + intake.directory
      var number = 2
      while FileManager.default.fileExists(atPath: target) {
        target = archive + "/" + SpaceIntake.space + "-" + intake.directory + "-\(number)"
        number += 1
      }
      try FileManager.default.moveItem(atPath: intake.path, toPath: target)
      try ISO8601DateFormatter().string(from: now).write(
        toFile: target + "/" + Self.archivedAtFile, atomically: true, encoding: .utf8)
      archived.append(target)
    }
    return archived
  }

  /// Returns the scratch spaces without terminals whose directory, `space.yaml` and `NOTES.md` are all older than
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
