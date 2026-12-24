import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct CommandTreeAliasTests {
  /// The trees of the commands nailgun and nailgun-core share.
  private let trees: [(String, CommandTree)] = [
    ("space", SpaceCLI.commandTree), ("mesh", MeshCLI.commandTree), ("git", GitCLI.commandTree),
    ("machine", MachineCLI.commandTree), ("ssh", SSHCLI.commandTree),
  ]

  /// Returns the path of each node under `nodes` with no alias, its name longer than 2 characters, and of each name or
  /// alias two siblings share.
  private func problems(_ nodes: [CommandTree.Node], path: String) -> [String] {
    var found: [String] = []
    var seen: [String: String] = [:]
    for node in nodes {
      let here = path + " " + node.name
      if node.aliases.isEmpty && node.name.count > 2 {
        found.append("\(here): no alias")
      }
      for token in [node.name] + node.aliases {
        if let other = seen[token] {
          found.append("\(here): \(token) is also \(other)'s")
        }
        seen[token] = node.name
      }
      found += problems(node.children, path: here)
    }
    return found
  }

  @Test func everyCommandHasAnAliasSharedWithNoSibling() {
    for (name, tree) in trees {
      #expect(problems(tree.nodes, path: name) == [])
    }
  }

  @Test func aHelpForADelegatedCommandGoesToItsOwnHelp() {
    let delegated = [["mesh"], ["utils", "ssh"]]
    #expect(CommandTree.delegatingHelp(["help", "mesh", "sync"], to: delegated) == ["mesh", "help", "sync"])
    #expect(CommandTree.delegatingHelp(["help", "utils", "ssh"], to: delegated) == ["utils", "ssh", "help"])
    #expect(CommandTree.delegatingHelp(["help", "utils"], to: delegated) == ["help", "utils"])
    #expect(CommandTree.delegatingHelp(["mesh", "sync"], to: delegated) == ["mesh", "sync"])
  }

  @Test func dispatchRunsACommandByItsAliasAndShowsHelp() {
    let tree = GitCLI.commandTree
    #expect(tree.dispatch(["sy", "--no-pull"], program: "git") == .run(command: "sync", arguments: ["--no-pull"]))
    if case .help(let text, let status) = tree.dispatch([], program: "git") {
      #expect(status == 1)
      #expect(text.contains("  sync (sy)"))
    } else {
      Issue.record("no help without arguments")
    }
    if case .help(_, let status) = tree.dispatch(["help", "leaks"], program: "git") {
      #expect(status == 0)
    } else {
      Issue.record("no help for help leaks")
    }
    if case .unknown(let text) = tree.dispatch(["nope"], program: "git") {
      #expect(text.hasPrefix("No command nope"))
    } else {
      Issue.record("nope ran")
    }
  }

  @Test func aWordNamingNoCommandOfItsGroupIsUnknown() {
    typealias Node = CommandTree.Node
    let tree = CommandTree(nodes: [
      Node(
        name: "todo", aliases: ["t"], summary: "Todos",
        children: [
          Node(name: "list", aliases: ["ls"], summary: "List", detail: ""),
          Node(name: "add", aliases: ["a"], summary: "Add", detail: "<title>", passThrough: true),
        ]),
      Node(name: "open", aliases: ["o"], summary: "Open", detail: "<path>", passThrough: true),
    ])
    #expect(tree.unknownCommand(["todo", "nope"])! == (["todo"], "nope"))
    #expect(tree.unknownCommand(["todo", "list", "extra"]) == nil)
    #expect(tree.unknownCommand(["todo", "ls"]) == nil)
    #expect(tree.unknownCommand(["todo", "add", "anything"]) == nil)
    #expect(tree.unknownCommand(["todo", "--json"]) == nil)
    #expect(tree.unknownCommand(["open", "file"]) == nil)
    #expect(tree.unknownCommand(["nope"]) == nil)
  }
}
