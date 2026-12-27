import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct AgentSubagentsTests {
  /// A finder answering each query with the rows of `rows` whose parent it names.
  private func finder(_ rows: [[String: Any]]) -> AgentSessionFinder {
    AgentSessionFinder(home: "/nowhere") { query in
      let matching = rows.filter { query.contains("'\($0["parent_id"] as? String ?? "")'") }
      return try? JSONSerialization.data(withJSONObject: matching)
    }
  }

  private let rows: [[String: Any]] = [
    ["id": "a", "parent_id": "root", "title": "Busy", "agent": "general", "time_updated": 2, "time_busy": 5],
    ["id": "b", "parent_id": "root", "title": "Done", "time_updated": 1, "time_busy": 5, "time_idle": 9],
    ["id": "c", "parent_id": "b", "title": "Nested", "time_updated": 3, "time_busy": 7],
    ["id": "d", "parent_id": "root", "time_updated": 4, "time_busy": 5, "time_archived": 6],
  ]

  @Test func listsTheRunningOnesAndTheParentsOfRunningOnesDepthFirst() {
    let found = finder(rows).subagents(of: ["opencode:root"])
    #expect(found.map(\.id) == ["b", "c", "a"])
    #expect(found.map(\.status) == ["idle", "working", "working"])
    #expect(found.map(\.parent) == ["opencode:root", "opencode:b", "opencode:root"])
    #expect(found.last?.agent == "general")
  }

  @Test func listsTheIdleOnesWhenAsked() {
    #expect(finder(rows).subagents(of: ["opencode:root"], idle: true).map(\.id) == ["b", "c", "a"])
    let idleLeaf: [[String: Any]] = [["id": "x", "parent_id": "root", "time_busy": 1, "time_idle": 2]]
    #expect(finder(idleLeaf).subagents(of: ["opencode:root"]).isEmpty)
    #expect(finder(idleLeaf).subagents(of: ["opencode:root"], idle: true).map(\.id) == ["x"])
  }

  @Test func ignoresOtherTools() {
    #expect(finder(rows).subagents(of: ["claude:root", "bad"]).isEmpty)
  }
}
