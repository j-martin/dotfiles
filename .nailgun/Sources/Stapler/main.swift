import Foundation
import StaplerCore

// `stapler space <command>` (or `s`) is `nailgun space <command>`; `stapler <command>` is a shortcut, but
// `stapler machine` and `stapler ssh` are `nailgun utils machine` and `nailgun utils ssh`, `stapler git` is
// `nailgun git`, and `stapler daemon sync` and `stapler daemon mesh` are `nailgun daemon sync` and `nailgun daemon mesh`.
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "machine" {
  exit(MachineCLI.run(Array(arguments.dropFirst()), program: "stapler machine"))
}
if Array(arguments.prefix(2)) == ["daemon", "mesh"] {
  exit(MeshCLI.run(Array(arguments.dropFirst(2)), program: "stapler daemon mesh"))
}
// What the nodes from before `daemon mesh` run over ssh (`stapler mesh serve`), until each machine is rebuilt.
if arguments.first == "mesh" {
  exit(MeshCLI.run(Array(arguments.dropFirst()), program: "stapler daemon mesh"))
}
if Array(arguments.prefix(2)) == ["daemon", "sync"] {
  exit(GitCLI.homeSync(Array(arguments.dropFirst(2)), program: "stapler daemon sync"))
}
if arguments.first == "git" {
  exit(GitCLI.run(Array(arguments.dropFirst()), program: "stapler git"))
}
if arguments.first == "ssh" {
  exit(SSHCLI.run(Array(arguments.dropFirst()), program: "stapler ssh"))
}
if arguments.first == "space" || arguments.first == "s" {
  arguments.removeFirst()
}
exit(SpaceCLI.run(arguments, program: "stapler space"))
