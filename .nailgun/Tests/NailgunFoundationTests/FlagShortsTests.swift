import Testing

@testable import NailgunFoundation

@Suite struct FlagShortsTests {
  @Test func everyFlagOfTheFoundationTreesHasAShorthand() {
    let trees: [(String, CommandTree)] = [
      ("space", SpaceCLI.commandTree), ("mesh", MeshCLI.commandTree), ("git", GitCLI.commandTree),
      ("ssh", SSHCLI.commandTree), ("machine", MachineCLI.commandTree),
    ]
    for (program, tree) in trees {
      #expect(FlagShorts.problems(tree, program: program) == [])
    }
  }

  @Test func readsTheFlagsOfASynopsis() {
    let flags = FlagShorts.flags(in: "[--space <space>] [--all|-a] [--dry-run] [--] [text...]")
    #expect(
      flags == [
        .init(name: "space", short: nil, valued: true), .init(name: "all", short: "a", valued: false),
        .init(name: "dry-run", short: nil, valued: false),
      ])
  }

  private let node = CommandTree.Node(
    name: "send", summary: "Send", detail: "[--space <space>] [--force] [text...]")

  @Test func expandsTheShorthandsOfACommand() {
    #expect(FlagShorts.expand(["-s", "box", "-f", "hi"], for: node) == ["--space", "box", "--force", "hi"])
  }

  @Test func leavesAValueAndWhatFollowsDoubleDashAlone() {
    #expect(FlagShorts.expand(["-s", "-f", "--", "-f"], for: node) == ["--space", "-f", "--", "-f"])
  }

  @Test func stopsAtTheFirstPositionalOfACommandHandingItsArgumentsOn() {
    let run = CommandTree.Node(
      name: "run", summary: "Run", detail: "[--command] [directory] [command...]", passThrough: true)
    #expect(FlagShorts.expand(["-c", "dir", "claude", "-c"], for: run) == ["--command", "dir", "claude", "-c"])
  }

  @Test func reportsAClash() {
    let clash = CommandTree.Node(name: "x", summary: "X", detail: "[--file] [--force]")
    #expect(FlagShorts.problems(of: clash) == ["-f stands for --file and --force"])
  }

  @Test func showsTheShorthandsInTheHelp() {
    let tree = CommandTree(nodes: [node])
    #expect(tree.renderUsage(for: ["send"], program: "p")?.contains("Flags: -f (--force), -s (--space)") == true)
  }
}
