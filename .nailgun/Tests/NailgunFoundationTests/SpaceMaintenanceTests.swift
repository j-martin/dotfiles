import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceMaintenanceTests {
  let day = 86400.0

  private func age(_ path: String, days: Double) throws {
    let date = Date().addingTimeInterval(-days * day)
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
  }

  @Test func prunesTheArchivesOlderThanTheirDays() throws {
    let temp = try TemporaryDirectory()
    let old = try temp.directory("spaces/.archive/20261001-old")
    let marked = try temp.directory("spaces/.archive/20261101-marked")
    let fresh = try temp.directory("spaces/.archive/20261201-fresh")
    try age(old, days: 40)
    try ISO8601DateFormatter().string(from: Date().addingTimeInterval(-31 * day)).write(
      toFile: marked + "/" + SpaceMaintenance.archivedAtFile, atomically: true, encoding: .utf8)
    let maintenance = SpaceMaintenance(store: SpaceStore(root: temp.path + "/spaces"), terminals: FakeTerminals())
    #expect(try maintenance.prune(days: 30).map(\.directory).sorted() == ["20261001-old", "20261101-marked"])
    #expect(!FileManager.default.fileExists(atPath: old))
    #expect(FileManager.default.fileExists(atPath: fresh))
  }

  @Test func findsTheIdleScratchSpacesWithoutTerminals() throws {
    let temp = try TemporaryDirectory()
    let idle = try temp.directory("spaces/20261101-scratch-idle")
    let busy = try temp.directory("spaces/20261102-scratch-busy")
    let task = try temp.directory("spaces/20261103-task")
    for path in [idle, busy, task] {
      try age(path, days: 10)
    }
    let terminals = FakeTerminals()
    let maintenance = SpaceMaintenance(store: SpaceStore(root: temp.path + "/spaces"), terminals: terminals)
    #expect(
      try maintenance.idleScratch(days: 7).map(\.directory).sorted() == [
        "20261101-scratch-idle", "20261102-scratch-busy",
      ])
    terminals.running = [SpaceTerminal(address: "t1", cwd: busy)]
    #expect(try maintenance.idleScratch(days: 7).isEmpty)
    try age(idle, days: 1)
    terminals.running = []
    #expect(try maintenance.idleScratch(days: 7).map(\.directory) == ["20261102-scratch-busy"])
  }

  @Test func archivesTheIdleIntakeDirectoriesWithoutTerminals() throws {
    let temp = try TemporaryDirectory()
    let idle = try temp.directory("spaces/intake/20261201-080000-idle")
    let noted = try temp.directory("spaces/intake/20261201-100000-noted")
    try "# Notes\n".write(toFile: noted + "/NOTES.md", atomically: true, encoding: .utf8)
    for path in [idle, noted] {
      try age(path, days: 5)
    }
    let terminals = FakeTerminals()
    terminals.running = [SpaceTerminal(address: "t1", cwd: idle)]
    let maintenance = SpaceMaintenance(store: SpaceStore(root: temp.path + "/spaces"), terminals: terminals)
    #expect(try maintenance.archiveIntakes(days: 3).isEmpty)
    terminals.running = []
    let archived = try maintenance.archiveIntakes(days: 3)
    #expect(archived.map { ($0 as NSString).lastPathComponent } == ["intake-20261201-080000-idle"])
    #expect(!FileManager.default.fileExists(atPath: idle))
    #expect(FileManager.default.fileExists(atPath: noted))
    #expect(FileManager.default.fileExists(atPath: (archived.first ?? "") + "/" + SpaceMaintenance.archivedAtFile))
    #expect(maintenance.expiredArchives(days: 30).isEmpty)
  }

  @Test func mergedAreTheDatedSpacesWithEveryPRClosedOneMerged() {
    func space(_ name: String, _ states: [String]) -> Space {
      var config = SpaceConfig()
      config.prs = states.enumerated().map {
        SpacePullRequest(url: "https://github.com/o/r/pull/\($0.offset)", state: $0.element)
      }
      return Space(path: "/s/" + name, config: config)
    }
    let spaces = [
      space("20261201-merged", ["merged", "closed"]), space("20261201-open", ["merged", "open"]),
      space("20261201-closed", ["closed"]), space("20261201-none", []), space("catchall", ["merged"]),
    ]
    #expect(SpaceMaintenance.merged(spaces).map(\.directory) == ["20261201-merged"])
  }
}
