import Testing

@testable import NailgunFoundation

@Suite struct CommandAliasesTests {
  private typealias Node = CommandTree.Node

  @Test func namesEachCommandAfterTheShortestAliasOfEachWord() {
    let mesh = CommandTree(nodes: [
      Node(name: "sync", aliases: ["sy"], summary: "", detail: ""),
      Node(name: "list", summary: "", detail: ""),
    ])
    let root = CommandTree(nodes: [Node(name: "mesh", aliases: ["me", "m"], summary: "", detail: "")])
    let aliases = CommandAliases.aliases(
      CommandAliases.grafted(root, [["mesh"]: mesh]), prefix: "n", program: "nailgun")
    #expect(aliases.map(\.alias) == ["nm", "nmsy", "nmlist"])
    #expect(aliases.map(\.command) == ["nailgun mesh", "nailgun mesh sync", "nailgun mesh list"])
  }

  @Test func neverShadowsACommandAnAliasOrAFunction() {
    let script = CommandAliases.zsh([("nmsy", "nailgun mesh sync")])
    #expect(
      script.contains(
        "(( ${+commands[nmsy]} || ${+aliases[nmsy]} || ${+functions[nmsy]} )) || alias nmsy='nailgun mesh sync'"))
  }
}
