import NailgunFoundation
import Testing

@Suite struct CommandTreeTests {
  let tree = CommandTree(
    nodes: [
      CommandTree.Node(
        name: "create", aliases: ["c"], summary: "Create a space",
        detail: "<name> [--show]\n\n  Creates a work space.",
        children: [
          CommandTree.Node(
            name: "review", aliases: ["re"], summary: "Create a review space",
            detail: "<pr url>\n\n  Reviews a PR."),
          CommandTree.Node(
            name: "intake", aliases: ["i", "f"], summary: "Start from a request",
            detail: "[text...]\n\n  Runs intake."),
        ],
        runnable: true),
      CommandTree.Node(
        name: "delete", aliases: ["rm", "d"], summary: "Remove spaces",
        detail: "[space] [--all]\n\n  Removes spaces."),
      CommandTree.Node(
        name: "repositories", aliases: ["repos", "repo", "r"], summary: "Manage repositories",
        children: [
          CommandTree.Node(
            name: "add", aliases: ["a"], summary: "Add repositories",
            detail: "[--repository <repo>]\n\n  Adds repositories."),
          CommandTree.Node(
            name: "git", aliases: ["g"], summary: "Run git in each repository",
            detail: "<git args...>\n\n  Runs git.", passThrough: true),
        ]),
    ],
    footer: "Run `<command> --help` for details.")

  @Test func expandsMultiLevelAliasesAndHelp() {
    #expect(tree.expand(["r", "a", "--directories"]) == ["repositories", "add", "--directories"])
    #expect(tree.expand(["c", "i", "--dry-run"]) == ["create", "intake", "--dry-run"])
    #expect(tree.expand(["c", "PLT-123"]) == ["create", "PLT-123"])
    #expect(tree.expand(["help", "repo", "a"]) == ["help", "repositories", "add"])
    #expect(tree.expand(["rm", "-a"]) == ["delete", "--all"])
  }

  @Test func resolvesHelpPathsAndPassThrough() {
    #expect(tree.helpPath([]) == [])
    #expect(tree.helpPath(["--help"]) == [])
    #expect(tree.helpPath(["help"]) == [])
    #expect(tree.helpPath(["help", "repositories"]) == ["repositories"])
    #expect(tree.helpPath(["help", "repositories", "add"]) == ["repositories", "add"])
    #expect(tree.helpPath(["repositories"]) == ["repositories"])
    #expect(tree.helpPath(["repositories", "--help"]) == ["repositories"])
    #expect(tree.helpPath(["repositories", "add", "-h"]) == ["repositories", "add"])
    #expect(tree.helpPath(["create", "review", "--help"]) == ["create", "review"])
    #expect(tree.helpPath(["create", "--help"]) == ["create"])
    #expect(tree.helpPath(["create", "PLT-123"]) == nil)
    #expect(tree.helpPath(["repositories", "git", "--help"]) == ["repositories", "git"])
    #expect(tree.helpPath(["repositories", "git", "log", "--help"]) == nil)
    #expect(tree.helpPath(["delete", "--", "--help"]) == nil)
  }

  @Test func rendersInlineAliasesInRootAndGroupUsage() {
    let root = tree.renderUsage(for: [], program: "nailgun space") ?? ""
    #expect(root.contains("create (c)"))
    #expect(root.contains("delete (rm, d)"))
    #expect(root.contains("repositories (repos, repo, r)"))
    #expect(root.contains("Commands:"))
    #expect(root.contains("Groups:"))

    let group = tree.renderUsage(for: ["repositories"], program: "nailgun space") ?? ""
    #expect(group.contains("Usage: nailgun space repositories <command> [options]"))
    #expect(group.contains("add (a)"))
    #expect(group.contains("git (g)"))

    let leaf = tree.renderUsage(for: ["repositories", "add"], program: "nailgun space") ?? ""
    #expect(leaf.contains("Usage: nailgun space repositories add [--repository <repo>]"))
    #expect(leaf.contains("Aliases: a"))

    let createHelp = tree.renderUsage(for: ["create"], program: "nailgun space") ?? ""
    #expect(createHelp.contains("Subcommands:"))
    #expect(createHelp.contains("review (re)"))
    #expect(createHelp.contains("intake (i, f)"))
  }

  @Test func everyCLIOfNailgunCoreAnswersHelpInTheTreesFormat() {
    for (tree, program) in [
      (MeshCLI.commandTree, "nailgun mesh"), (GitCLI.commandTree, "nailgun git"),
      (SSHCLI.commandTree, "nailgun utils ssh"), (MachineCLI.commandTree, "nailgun utils machine"),
    ] {
      #expect(tree.help([], program: program)?.status == 1)
      #expect(tree.help(["help"], program: program)?.text.hasPrefix("Usage: \(program) <command|group>") == true)
      let first = tree.nodes[0]
      let help = tree.help(tree.expand([first.aliases.first ?? first.name, "--help"]), program: program)
      #expect(help?.text.hasPrefix("Usage: \(program) \(first.name)") == true)
      #expect(help?.status == 0)
      #expect(tree.help([first.name, "x"], program: program) == nil)
      #expect(tree.help(["help", "nope"], program: program)?.status == 1)
    }
  }

  @Test func showsACommandWithoutArgumentsWithoutATrailingSpace() {
    let usage = MeshCLI.commandTree.renderUsage(for: ["clipboard"], program: "nailgun mesh")
    #expect(usage?.hasPrefix("Usage: nailgun mesh clipboard\n") == true)
  }
}
