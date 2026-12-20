import Foundation
import StaplerCore

// `stapler space <command>` (or `s`) is `nailgun space <command>`; `stapler <command>` is a shortcut, but
// `stapler machine` and `stapler ssh` are `nailgun utils machine` and `nailgun utils ssh`, and `stapler mesh` is
// `nailgun mesh`.
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "machine" {
  exit(MachineCLI.run(Array(arguments.dropFirst()), program: "stapler machine"))
}
if arguments.first == "mesh" {
  exit(MeshCLI.run(Array(arguments.dropFirst()), program: "stapler mesh"))
}
if arguments.first == "ssh" {
  exit(SSHCLI.run(Array(arguments.dropFirst()), program: "stapler ssh"))
}
if arguments.first == "space" || arguments.first == "s" {
  arguments.removeFirst()
}
exit(SpaceCLI.run(arguments, program: "stapler space"))
