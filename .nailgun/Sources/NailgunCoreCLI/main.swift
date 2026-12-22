import Foundation
import NailgunFoundation

// `nailgun-core space <command>` (or `s`) is `nailgun space <command>`; `nailgun-core <command>` is a shortcut, but
// `nailgun-core machine` and `nailgun-core ssh` are `nailgun utils machine` and `nailgun utils ssh`, `nailgun-core git` is
// `nailgun git`, and `nailgun-core daemon sync` and `nailgun-core daemon mesh` are `nailgun daemon sync` and `nailgun daemon mesh`.
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "machine" {
  exit(MachineCLI.run(Array(arguments.dropFirst()), program: "nailgun-core machine"))
}
if Array(arguments.prefix(2)) == ["daemon", "mesh"] {
  exit(MeshCLI.run(Array(arguments.dropFirst(2)), program: "nailgun-core daemon mesh"))
}
// What the nodes from before `daemon mesh` run over ssh (`nailgun-core mesh serve`), until each machine is rebuilt.
if arguments.first == "mesh" {
  exit(MeshCLI.run(Array(arguments.dropFirst()), program: "nailgun-core daemon mesh"))
}
if Array(arguments.prefix(2)) == ["daemon", "sync"] {
  exit(GitCLI.homeSync(Array(arguments.dropFirst(2)), program: "nailgun-core daemon sync"))
}
if arguments.first == "git" {
  exit(GitCLI.run(Array(arguments.dropFirst()), program: "nailgun-core git"))
}
if arguments.first == "ssh" {
  exit(SSHCLI.run(Array(arguments.dropFirst()), program: "nailgun-core ssh"))
}
if arguments.first == "space" || arguments.first == "s" {
  arguments.removeFirst()
}
exit(SpaceCLI.run(arguments, program: "nailgun-core space"))
