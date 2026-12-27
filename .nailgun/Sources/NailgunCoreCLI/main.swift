import Foundation
import NailgunFoundation

// `nailgun-core` is laid out as `nailgun` is, with what runs without the app: `space`, `git`, `daemon sync`, `mesh`,
// `utils machine` and `utils ssh` are the same commands, with the same aliases. `daemon mesh`, `mesh`'s former place,
// still runs it for the links and the systemd unit started that way.
typealias Node = CommandTree.Node

/// The commands of `nailgun-core`, their aliases, summaries and `--help`, as `nailgun`'s (`NailgunCLI.tree`).
let tree = CommandTree(
  nodes: [
    Node(
      name: "space", aliases: ["s"], summary: "Project/task spaces in ~/src/spaces, see `space help`",
      detail: "<command>\n\nProject/task spaces in ~/src/spaces, see `space help`.", passThrough: true),
    Node(
      name: "git", aliases: ["g"], summary: "Git workflows, e.g. `git sync`, see `git help`",
      detail: "<command>\n\nGit workflows, e.g. `git sync`, see `git help`.", passThrough: true),
    Node(
      name: "mesh", aliases: ["m", "me"], summary: "The machines sharing events over ssh, see `mesh help`",
      detail: "<command>\n\nThe machines sharing events over ssh, see `mesh help`.", passThrough: true),
    Node(
      name: "daemon", aliases: ["d"], summary: "Sync the dotfiles, as nailgun's daemon group does",
      children: [
        Node(
          name: "sync", aliases: ["sy"],
          summary: "Sync the dotfiles, then rebuild nailgun-core when its sources changed",
          detail: """
            [git sync options]

            Sync the dotfiles (`git sync` of ~/.files.git with ~ as work tree, see `git help`), then install the tools
            of the global mise config (`mise install` in ~), and rebuild nailgun-core when the pull changed its
            sources.
            """, passThrough: true),
        Node(
          name: "mesh", aliases: ["me"], summary: "Former place of `mesh`, kept for the links still running it",
          detail: "<command>\n\nThe former place of `mesh`, kept for the links and units still running it.",
          passThrough: true),
      ]),
    Node(
      name: "utils", aliases: ["u"], summary: "This machine's env, and keys and reverse tunnels for the hosts",
      children: [
        Node(
          name: "machine", aliases: ["m"],
          summary: "This machine's env (work, personal, ...), see `utils machine help`",
          detail: "<command>\n\nThis machine's env (work, personal, ...), see `utils machine help`.",
          passThrough: true),
        Node(
          name: "ssh", aliases: ["sh"], summary: "Keys for the hosts and reverse tunnels (sshr), see `utils ssh help`",
          detail: "<command>\n\nKeys for the hosts and reverse tunnels (sshr), see `utils ssh help`.",
          passThrough: true),
      ]),
  ],
  footer: """
    nailgun's commands that run without the app, e.g. on a Linux box, laid out as `nailgun` is (alias ngc).
    Run `nailgun-core <command|group> --help` (or `nailgun-core help <path...>`) for details.
    A command printing JSON takes `--output json|yaml` (`-o`, `j` and `y` for short), `--json` standing for `--output json`.
    """)

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

/// The commands showing their own tree's help.
let delegated = [["space"], ["git"], ["mesh"], ["daemon", "mesh"], ["utils", "machine"], ["utils", "ssh"]]
let arguments = CommandTree.delegatingHelp(
  tree.expand(OutputFormat.extractOrExit(Array(CommandLine.arguments.dropFirst()))), to: delegated)
let rest = Array(arguments.dropFirst())
let program = "nailgun-core"
if !delegated.contains(where: { arguments.starts(with: $0) }) {
  switch tree.dispatch(arguments, program: program) {
  case .help(let text, let status):
    print(text)
    exit(status)
  case .unknown(let text):
    fail(text)
  case .run:
    break
  }
}
switch arguments.first {
case "space":
  exit(SpaceCLI.run(rest, program: "nailgun-core space"))
case "git":
  exit(GitCLI.run(rest, program: "nailgun-core git"))
case "daemon":
  switch rest.first {
  case "sync":
    exit(GitCLI.homeSync(Array(rest.dropFirst()), program: "nailgun-core daemon sync"))
  case "mesh", "me":
    exit(MeshCLI.run(Array(rest.dropFirst()), program: "nailgun-core mesh"))
  default:
    fail(tree.renderUsage(for: ["daemon"], program: program) ?? "")
  }
case "mesh":
  exit(MeshCLI.run(rest, program: "nailgun-core mesh"))
case "utils":
  switch rest.first {
  case "machine":
    exit(MachineCLI.run(Array(rest.dropFirst()), program: "nailgun-core utils machine"))
  case "ssh":
    exit(SSHCLI.run(Array(rest.dropFirst()), program: "nailgun-core utils ssh"))
  default:
    fail(tree.renderUsage(for: ["utils"], program: program) ?? "")
  }
default:
  fail(tree.renderUsage(for: [], program: program) ?? "")
}
