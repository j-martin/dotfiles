import Foundation
import NailgunFoundation

// `nailgun-core` is laid out as `nailgun` is, with what runs without the app: `space`, `git`, `daemon sync`, `mesh`,
// `utils machine` and `utils ssh` are the same commands, with the same aliases. `daemon mesh`, `mesh`'s former place,
// still runs it for the links and the systemd unit started that way.
let usage = """
  Usage: nailgun-core <command> [options]

  nailgun's commands that run without the app, e.g. on a Linux box, laid out as `nailgun` is (alias ngc).

  Commands:
    space (s) <command>      Project/task spaces in ~/src/spaces, see `space help`
    git (g) <command>        Git workflows, e.g. `git sync`, see `git help`
    daemon (d) sync (sy)     Sync the dotfiles, then rebuild nailgun-core when its sources changed
    mesh (m) <command>       The machines sharing events over ssh, see `mesh help`
    utils (u) machine        This machine's env (work, personal, ...), see `utils machine help`
    utils (u) ssh            Keys for the hosts and reverse tunnels (sshr), see `utils ssh help`
    help                     Show this help
  """

/// Returns `argument` with its alias resolved among `aliases`.
func resolved(_ argument: String?, _ aliases: [String: String]) -> String? {
  return argument.map { aliases[$0] ?? $0 }
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let rest = Array(arguments.dropFirst())
switch resolved(arguments.first, ["s": "space", "g": "git", "d": "daemon", "m": "mesh", "me": "mesh", "u": "utils"]) {
case "space":
  exit(SpaceCLI.run(rest, program: "nailgun-core space"))
case "git":
  exit(GitCLI.run(rest, program: "nailgun-core git"))
case "daemon":
  switch resolved(rest.first, ["sy": "sync", "me": "mesh"]) {
  case "sync":
    exit(GitCLI.homeSync(Array(rest.dropFirst()), program: "nailgun-core daemon sync"))
  case "mesh":
    exit(MeshCLI.run(Array(rest.dropFirst()), program: "nailgun-core mesh"))
  default:
    fail("Usage: nailgun-core daemon sync [options]")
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
    fail("Usage: nailgun-core utils <machine|ssh> [options]")
  }
case nil, "help", "--help", "-h":
  print(usage)
  exit(arguments.isEmpty ? 1 : 0)
default:
  fail("No command \(arguments[0])\n\n\(usage)")
}
