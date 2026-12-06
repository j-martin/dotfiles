import Testing

@testable import NailgunCore

@Suite struct HerdrAgentTreeTests {
  private func drawn(_ rows: [HerdrTreeRow<String>]) -> [String] {
    return rows.map { row in
      switch row {
      case .space(let name, let items): return "\(name) (\(items.joined(separator: ",")))"
      case .item(let branch, let item): return branch + item
      }
    }
  }

  @Test func groupsAgentsUnderTheirSpaceInTheOrderTheyComeFirst() {
    let spaces = ["a": "dotfiles", "b": "api", "c": "dotfiles"]
    let rows = HerdrAgentTree.rows(["a", "b", "c"]) { spaces[$0] }
    #expect(drawn(rows) == ["dotfiles (a,c)", "├─ a", "└─ c", "api (b)", "└─ b"])
  }

  @Test func nestsTheChildrenOfAnAgentUnderIt() {
    let children = ["a": ["a1", "a2"], "b": ["b1"]]
    let rows = HerdrAgentTree.rows(["a", "b"], space: { _ in "s" }, children: { children[$0] ?? [] })
    #expect(drawn(rows) == ["s (a,b)", "├─ a", "│  ├─ a1", "│  └─ a2", "└─ b", "   └─ b1"])
  }

  @Test func putsTheAgentsInNoSpaceInTheirOwnGroup() {
    let rows = HerdrAgentTree.rows(["a"]) { _ in nil }
    #expect(drawn(rows) == ["no space (a)", "└─ a"])
  }
}
