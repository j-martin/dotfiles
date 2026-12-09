import Testing

@testable import NailgunCore

@Suite struct HerdrAgentTreeTests {
  /// Draws the rows like `tree`, to compare them at a glance.
  private func drawn(_ rows: [HerdrTreeRow<String>]) -> [String] {
    return rows.map { row in
      switch row {
      case .space(let name, let items): return "\(name) (\(items.joined(separator: ",")))"
      case .item(let guide, let item):
        return guide.continuing.map { $0 ? "│ " : "  " }.joined() + (guide.last ? "└ " : "├ ") + item
      }
    }
  }

  @Test func groupsAgentsUnderTheirSpaceInTheOrderTheyComeFirst() {
    let spaces = ["a": "dotfiles", "b": "api", "c": "dotfiles"]
    let rows = HerdrAgentTree.rows(["a", "b", "c"]) { spaces[$0] }
    #expect(drawn(rows) == ["dotfiles (a,c)", "├ a", "└ c", "api (b)", "└ b"])
  }

  @Test func nestsTheChildrenOfAnAgentUnderIt() {
    let children = ["a": ["a1", "a2"], "b": ["b1"]]
    let rows = HerdrAgentTree.rows(["a", "b"], space: { _ in "s" }, children: { children[$0] ?? [] })
    #expect(drawn(rows) == ["s (a,b)", "├ a", "│ ├ a1", "│ └ a2", "└ b", "  └ b1"])
  }

  @Test func collapsesASpaceOfASingleAgentIntoItsRow() {
    let spaces = ["a": "dotfiles", "b": "api", "c": "dotfiles"]
    let rows = HerdrAgentTree.rows(["a", "b", "c"], space: { spaces[$0] }, collapsing: true)
    #expect(drawn(rows) == ["dotfiles (a,c)", "├ a", "└ c", "api (b)"])
  }

  @Test func keepsASingleAgentWithChildrenUnderItsSpace() {
    let rows = HerdrAgentTree.rows(["a"], space: { _ in "s" }, collapsing: true, children: { _ in ["a1"] })
    #expect(drawn(rows) == ["s (a)", "└ a", "  └ a1"])
  }

  @Test func putsTheAgentsInNoSpaceInTheirOwnGroup() {
    let rows = HerdrAgentTree.rows(["a"]) { _ in nil }
    #expect(drawn(rows) == ["no space (a)", "└ a"])
  }

  // space 0: agents 1 (child 2, 3) and 4; space 5: agent 6.
  private let parents: [Int?] = [nil, 0, 1, 1, 0, nil, 5]

  private func filtered(_ matching: Set<Int>) -> [String] {
    let matches = parents.indices.map { matching.contains($0) }
    return HerdrAgentTree.filter(parents: parents, matches: matches).map { row in
      let lines = row.guide.map { guide in
        guide.continuing.map { $0 ? "│" : " " }.joined() + (guide.last ? "└" : "├")
      }
      return "\(lines ?? "")\(row.index)\(row.context ? "?" : "")"
    }
  }

  @Test func showsTheSpaceAboveAMatchingAgentForContext() {
    #expect(filtered([4]) == ["0?", "└4"])
  }

  @Test func showsTheAgentAndSpaceAboveAMatchingChild() {
    #expect(filtered([3]) == ["0?", "└1?", " └3"])
  }

  @Test func showsEverythingUnderAMatchingSpace() {
    #expect(filtered([5]) == ["5", "└6?"])
  }

  @Test func redrawsTheLinesForTheRowsShown() {
    #expect(filtered([2, 4]) == ["0?", "├1?", "│└2", "└4"])
  }
}
